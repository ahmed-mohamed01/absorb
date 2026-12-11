#!/usr/bin/env python3
"""Lectern rename check for upstream syncs.

The fork renames the app from Absorb to Lectern (FORK_NOTES.md, "Lectern
rename"). Upstream keeps writing "Absorb", `absorb://` and `com.barnabas.absorb`
into new code, and none of it conflicts: it merges silently and the app shows
the old name, opens the official app's links or shares its widget signals.
This script finds those.

    python3 scripts/fork/lectern_check.py
        After a merge (or any time): the ids in the tree are still Lectern's,
        and lib/l10n/fork/lectern_strings.dart covers every translated string
        that names the app.

    python3 scripts/fork/lectern_check.py --target upstream/main
        Before a merge: also lists the lines upstream added since the last
        sync that name Absorb, use absorb:// or com.barnabas.absorb. Each is
        either renamed with a `// Fork` hook or left on purpose (internal
        names, see "Lectern rename: names kept as Absorb").

Exit 1 when anything is found. Fix stale strings with:

    dart run scripts/fork/make_lectern_strings.dart
"""

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
L10N = ROOT / "lib/l10n"
GENERATED = L10N / "fork/lectern_strings.dart"
GENERATOR = ROOT / "scripts/fork/make_lectern_strings.dart"

# Upstream ids that must not come back in the tree, for instance when a merge
# conflict is resolved by taking upstream's side.
FORBIDDEN = [
    (r"PRODUCT_BUNDLE_IDENTIFIER = com\.barnabas", "iOS bundle id"),
    (r'applicationId = "com\.barnabas', "Android application id"),
    (r"group\.com\.barnabas\.absorb", "iOS app group"),
    (r'android:scheme="absorb"', "Android link scheme"),
    (r"<string>absorb</string>", "iOS URL scheme"),
    (r"pounat/absorb", "upstream repo link"),
    # The word match below misses these: "A B S O R B" and "ABSORB" as text.
    (r"['\"]A ?B ?S ?O ?R ?B['\"]", "Absorb wordmark in text"),
    (r"['\"](absORB|ABSorb)['\"]", "Absorb pun in text"),
]
FORBIDDEN_PATHS = ["lib", "android/app", "ios", ":!lib/l10n"]

# Hooks that must stay, by file and the text they contain. Upstream's widget
# signal names stay in upstream's code; these swap them on the wire.
REQUIRED = [
    ("ios/AbsorbPlayerCore/Sources/AbsorbPlayerCore/Intents.swift",
     "let name = forkLecternSignal(name)", "widget signals posted under Lectern's names"),
    ("ios/Runner/AppDelegate.swift",
     "names.map(forkLecternSignal)", "widget signals observed under Lectern's names"),
    ("ios/Runner/AppDelegate.swift",
     ".map(forkUpstreamSignal)", "received widget signals mapped back"),
    ("lib/services/update_checker_service.dart",
     "static const _repo = forkRepoSlug;", "update checks read the fork's releases"),
    ("lib/services/setup_link_service.dart",
     "static const scheme = forkScheme;", "setup links use lectern://"),
    ("lib/services/oidc_service.dart",
     "_redirectUri = '$forkScheme://oauth'", "ABS sign-in returns to lectern://oauth"),
    ("lib/services/tv_pairing.dart",
     "uri.scheme.toLowerCase() == forkScheme", "TV pairing links use lectern://"),
    ("lib/services/api_service.dart",
     "userAgent => '$forkAppName/", "User-Agent says Lectern"),
    ("lib/services/api_service.dart",
     "packageName = forkAppId;", "Android Auto covers ask Lectern's provider"),
    ("lib/services/home_widget_service.dart",
     "_appGroupId = forkAppGroup;", "widget app group"),
    ("lib/main.dart",
     "forkLecternStringsDelegate, ...AppLocalizations", "translated strings say Lectern"),
    ("android/app/src/main/kotlin/com/barnabas/absorb/NowPlayingWidget.kt",
     '"Lectern"', "widget title"),
    ("android/app/src/gms/kotlin/com/barnabas/absorb/CastForegroundService.kt",
     'setContentTitle("Lectern")', "Cast notification title"),
    ("lib/screens/login_screen.dart",
     "ForkLecternMark(size: 44", "sign-in logo"),
    ("lib/widgets/auth_loading_screen.dart",
     "ForkLecternMark(size: 48", "loading screen logo"),
    ("lib/widgets/auth_loading_screen.dart",
     "forkAppWordmark, // Fork", "loading screen wordmark"),
    ("ios/Runner/SiriShortcuts.swift",
     "Nothing is playing in Lectern.", "Siri replies"),
]

# Added upstream lines worth a look, by what they contain.
ABSORB_WORD = re.compile(r"\bAbsorb\b")
# The spaced or upper-case wordmark ("A B S O R B", "ABSORB") and the wave
# logo, which no word match sees.
# Any case mix of the name as a whole string ("ABSORB", "absORB", "A B S O R B"),
# except plain lower-case "absorb", which is an id or scheme.
WORDMARK = re.compile(r"['\"](?!absorb['\"])(?i:a ?b ?s ?o ?r ?b)['\"]")
WAVE_LOGO = re.compile(r"\bAbsorbWaveIcon\(")
# Android widgets reach MainActivity by explicit intent, so their links
# never leave the app.
INTERNAL_LINK = re.compile(r"absorb://widget/")
# Method channels keep upstream's names: they never leave the app.
CHANNEL = re.compile(r"com\.barnabas\.absorb/")


def git(*args):
    return subprocess.run(
        ["git", *args], cwd=ROOT, capture_output=True, text=True, check=True
    ).stdout


def forbidden_ids():
    found = []
    for pattern, what in FORBIDDEN:
        result = subprocess.run(
            ["git", "grep", "-nE", pattern, "--", *FORBIDDEN_PATHS],
            cwd=ROOT, capture_output=True, text=True,
        )
        if result.returncode == 1:
            continue  # no match
        if result.returncode != 0:
            raise SystemExit(f"git grep failed: {result.stderr.strip()}")
        out = result.stdout
        for line in out.splitlines():
            path, no, text = line.split(":", 2)
            if text.lstrip().startswith(("//", "*", "<!--", "#")):
                continue  # a comment naming the old form is not the app showing it
            found.append(f"{path}:{no}  {what}")
    return found


def missing_hooks():
    found = []
    for path, text, what in REQUIRED:
        f = ROOT / path
        if not f.exists() or text not in f.read_text():
            found.append(f"{path}  {what}: `{text}` is gone")
    return found


def _generator_set(name):
    src = GENERATOR.read_text()
    block = re.search(rf"const {name} = <String>\{{(.*?)\}};", src, re.S)
    return set(re.findall(r"'(\w+)'", block.group(1))) if block else set()


def _excluded_keys():
    return _generator_set("_excluded")


def _lectern(text):
    return ABSORB_WORD.sub("Lectern", text.replace("absorb://", "lectern://"))


def stale_strings():
    """Keys the generated override should cover but doesn't, or covers but
    no longer needs to, per language."""
    excluded = _excluded_keys()
    en = json.loads((L10N / "app_en.arb").read_text())
    selected = {
        k
        for k, v in en.items()
        if not k.startswith("@")
        and isinstance(v, str)
        and k not in excluded
        and (ABSORB_WORD.search(v) or "absorb://" in v)
    } | _generator_set("_wordmark")
    generated = GENERATED.read_text() if GENERATED.exists() else ""
    mixin = re.search(r"mixin _Lectern on \w+ \{(.*?)\n\}", generated, re.S)
    have = set(
        re.findall(r"String (?:get )?(\w+)\s*(?:=>|\()", mixin.group(1) if mixin else "")
    )
    problems = []
    for k in sorted(selected - have):
        problems.append(f"all: {k} names Absorb but is not overridden")
    for k in sorted(have - selected):
        problems.append(f"all: {k} is overridden but no longer needs it")
    abstract = (L10N / "app_localizations.dart").read_text()
    for lang in re.findall(r"case '(\w+)':", abstract):
        if lang != lang.lower():
            problems.append(f"{lang}: locale variant the generator can't handle yet")
            continue
        if not re.search(rf"^class _Lectern{lang.capitalize()} =", generated, re.M):
            problems.append(f"{lang}: no _Lectern class for this language")
    return problems


def _wanted(path):
    if path.startswith("lib/l10n/"):
        return False  # translations: covered by stale_strings
    if "/fork/" in path or path.startswith("test/"):
        return False
    return path.startswith(("lib/", "android/", "ios/", "macos/")) or path in (
        "pubspec.yaml",
    )


def upstream_additions(target):
    base = git("merge-base", "HEAD", target).strip()
    diff = git("diff", "-U0", "--no-color", base, target)
    found = []
    path, line_no = None, 0
    for raw in diff.splitlines():
        if raw.startswith("+++ "):
            path = raw[6:] if raw.startswith("+++ b/") else None
            continue
        hunk = re.match(r"@@ -\S+ \+(\d+)", raw)
        if hunk:
            line_no = int(hunk.group(1))
            continue
        if not raw.startswith("+") or raw.startswith("+++"):
            continue
        text = raw[1:]
        here = line_no
        line_no += 1
        if not path or not _wanted(path):
            continue
        reasons = []
        if "absorb://" in text and not INTERNAL_LINK.search(text):
            reasons.append("absorb:// link")
        if "com.barnabas.absorb" in CHANNEL.sub("", text):
            reasons.append("com.barnabas.absorb id")
        # Any code line: the whole word Absorb is never an identifier (those
        # are AbsorbWaveIcon and the like), so it is text, including lines
        # inside multi-line strings.
        if ABSORB_WORD.search(text) and not text.lstrip().startswith(
            ("//", "///", "*", "/*", "<!--", "#")
        ):
            reasons.append('"Absorb" in text')
        if WORDMARK.search(text):
            reasons.append("Absorb wordmark")
        if WAVE_LOGO.search(text):
            reasons.append("Absorb wave logo")
        if reasons:
            found.append(f"{path}:{here}  {', '.join(reasons)}\n      {text.strip()[:110]}")
    return found


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--target", help="upstream ref about to be merged, e.g. upstream/main")
    args = ap.parse_args()

    sections = [
        ("Upstream ids back in the tree", forbidden_ids()),
        ("Rename hooks missing", missing_hooks()),
        ("Translated strings out of step (rerun make_lectern_strings.dart)", stale_strings()),
    ]
    if args.target:
        sections.append(
            (f"Lines {args.target} added that name Absorb (rename or leave on purpose)",
             upstream_additions(args.target))
        )

    total = 0
    for title, items in sections:
        if items:
            print(f"{title}: {len(items)}")
            for item in items:
                print(f"  {item}")
            total += len(items)
    if total:
        sys.exit(1)
    print("Lectern rename: nothing found.")


if __name__ == "__main__":
    main()
