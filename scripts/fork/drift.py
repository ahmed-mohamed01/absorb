#!/usr/bin/env python3
"""Upstream drift check for the Absorb fork.

The fork replaces some upstream code: a fork copy of a file or class, or
upstream code kept in place but skipped by a hook. Upstream keeps fixing that
code, and those fixes merge without a conflict while the fork's path never
runs them. This script makes those fixes visible.

It reads the "Copies and bypasses" table in FORK_NOTES.md:

    | Upstream file | Upstream code | Fork replacement | Reviewed at |
    | `lib/x.dart` | `_Foo`, `_bar` | `lib/fork/x.dart` | `f71a404a` |

"Upstream code" is a comma-separated list of symbols (class, method, function,
getter), or `*` for the whole file. "Reviewed at" is the upstream commit the
fork replacement was last checked against.

For every row it lists upstream commits after "Reviewed at" that changed the
listed code. Each hit must be ported to the fork replacement (or judged not to
matter), then the row is bumped:

    python3 scripts/fork/drift.py                 # report, exit 1 on hits
    python3 scripts/fork/drift.py --target MERGE_HEAD
    python3 scripts/fork/drift.py --bump lib/x.dart [--to REF]
    python3 scripts/fork/drift.py --bump-all [--to REF]
    python3 scripts/fork/drift.py --check         # every row still resolves
"""

import argparse
import re
import subprocess
import sys
from pathlib import Path

NOTES = 'FORK_NOTES.md'
SECTION = '## Copies and bypasses'


def git(*args, check=True):
    r = subprocess.run(['git', *args], capture_output=True, text=True)
    if check and r.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout if r.returncode == 0 else None


def root():
    return Path(git('rev-parse', '--show-toplevel').strip())


def strip_ticks(s):
    return s.strip().strip('`').strip()


def read_rows(text):
    """Rows of the table under SECTION, as dicts with their line index."""
    lines = text.split('\n')
    rows, inside = [], False
    for i, line in enumerate(lines):
        if line.startswith('## '):
            inside = line.strip() == SECTION
            continue
        if not inside or not line.startswith('|'):
            continue
        cells = [c.strip() for c in line.strip().strip('|').split('|')]
        if len(cells) < 4 or cells[0] in ('Upstream file',) or set(cells[0]) <= {'-', ' ', ':'}:
            continue
        symbols = [strip_ticks(s) for s in cells[1].split(',') if strip_ticks(s)]
        rows.append({
            'line': i,
            'path': strip_ticks(cells[0]),
            'symbols': symbols or ['*'],
            'fork': cells[2],
            'reviewed': strip_ticks(cells[3]),
        })
    return lines, rows


# ---- finding a symbol's line span in Dart / JS source -----------------------

DECL_PREFIX = r'^\s*(?:@\w+\s+)*(?:(?:static|final|const|late|external|factory|abstract|base|sealed|async|override|get|set)\s+)*'


def decl_patterns(sym):
    s = re.escape(sym)
    return [
        re.compile(rf'^\s*(?:abstract\s+|base\s+|sealed\s+|final\s+)*(?:class|mixin|enum|extension|typedef)\s+{s}\b'),
        re.compile(rf'^\s*function\s+{s}\s*\('),                      # JS function
        re.compile(rf'^\s*(?:var|let|const)\s+{s}\s*=\s*(?:async\s*)?(?:function\b|\()'),  # JS fn value
        re.compile(rf'^\s*(?:async\s+)?{s}\s*\([^;]*\)\s*\{{\s*$'),    # JS method
        # Dart member with a return type (records allowed): `Type name(`, `Type get name =>`
        re.compile(DECL_PREFIX + rf'(?:\([^)]*\)\??|[\w$][\w$<>?,\[\]. ]*)\s+(?:get\s+|set\s+)?{s}\s*(?:<[^>()]*>)?\s*(?:\(|=>|\{{)'),
        # Dart member without a return type: `name(...) {`, `name(...) =>`, `name(...) async`
        re.compile(DECL_PREFIX + rf'{s}\s*(?:<[^>()]*>)?\s*\([^;]*\)\s*(?:async\*?\s*|sync\*\s*)?(?:\{{|=>)'),
        # Dart top-level or field with an initializer: `const name = [`, `final Type name =`
        re.compile(rf'^\s*(?:static\s+)?(?:const|final|var|late)\s+(?:[\w$][\w$<>?,\[\]. ]*\s+)?{s}\s*='),
    ]


NOT_DECL = re.compile(r'^\s*(return|await|if|else|for|while|switch|case|throw|yield)\b|[=.]\s*$')


def find_span(src, sym):
    """(start, end) 1-based inclusive lines of sym's declaration, or None.

    `Class.member` finds the member inside that class only."""
    if '.' in sym:
        owner, member = sym.split('.', 1)
        outer = find_span(src, owner)
        if outer is None:
            return None
        lines = src.split('\n')
        inner_src = '\n'.join(lines[outer[0]:outer[1] - 1])  # the class body
        inner = find_span(inner_src, member)
        if inner is None:
            return None
        return outer[0] + inner[0], outer[0] + inner[1]
    lines = src.split('\n')
    pats = decl_patterns(sym)
    for i, line in enumerate(lines):
        if NOT_DECL.search(line):
            continue
        if not any(p.search(line) for p in pats):
            continue
        # A call like `foo(x);` on one line is not a declaration.
        if re.search(rf'\b{re.escape(sym)}\s*\(.*\)\s*;\s*$', line) and '=>' not in line and '{' not in line:
            continue
        end = block_end(lines, i)
        if end is not None:
            return i + 1, end + 1
    return None


def block_end(lines, start):
    """Index of the line closing the declaration starting at `start`."""
    depth, opened, i = 0, False, start
    arrow = False
    in_str = None
    while i < len(lines):
        line = lines[i]
        j = 0
        while j < len(line):
            c = line[j]
            if in_str:
                if c == '\\':
                    j += 2
                    continue
                if line.startswith(in_str, j):
                    j += len(in_str)
                    in_str = None
                    continue
                j += 1
                continue
            if line.startswith('//', j):
                break
            if line.startswith("'''", j) or line.startswith('"""', j):
                in_str = line[j:j + 3]
                j += 3
                continue
            if c in '\'"`':
                in_str = c
                j += 1
                continue
            if c in '({[':
                if c == '{' and depth == 0 and not arrow:
                    opened = True
                depth += 1
            elif c in ')}]':
                depth -= 1
                if opened and depth == 0 and c == '}':
                    return i
            elif line.startswith('=>', j) and depth <= 1 and not opened:
                arrow = True
            elif c == ';' and depth == 0 and (arrow or not opened):
                return i
            j += 1
        if in_str in ("'", '"', '`'):
            in_str = None  # single-line strings end at the line end
        i += 1
    return None


# ---- the check ---------------------------------------------------------------

HUNK = re.compile(r'^@@ -(\d+)(?:,(\d+))? ')


def old_ranges(parent, commit, path):
    out = git('diff', '-U0', '--no-color', parent, commit, '--', path, check=False) or ''
    ranges = []
    for line in out.split('\n'):
        m = HUNK.match(line)
        if m:
            start, count = int(m.group(1)), int(m.group(2) or '1')
            # A pure insertion (count 0) sits after line `start`.
            ranges.append((start, start + max(count, 1) - 1) if count else (start, start + 1))
    return ranges


def commits_since(reviewed, target, path):
    out = git('log', '--format=%H %s', '--no-merges', f'{reviewed}..{target}', '--', path, check=False)
    if out is None:
        return None
    return [l.split(' ', 1) for l in out.strip().split('\n') if l.strip()]


def check_row(row, target):
    """List of (sha, subject, [symbols hit]) for upstream changes to the row's code."""
    commits = commits_since(row['reviewed'], target, row['path'])
    if commits is None:
        return [('?', f"cannot read history from `{row['reviewed']}`", ['bad Reviewed at'])]
    hits = []
    for sha, subject in commits:
        if row['symbols'] == ['*']:
            hits.append((sha, subject, ['*']))
            continue
        parent = git('rev-parse', f'{sha}^', check=False)
        parent = parent.strip() if parent else None
        src = git('show', f'{parent}:{row["path"]}', check=False) if parent else None
        if src is None:
            hits.append((sha, subject, ['file added or moved']))
            continue
        ranges = old_ranges(parent, sha, row['path'])
        touched = []
        for sym in row['symbols']:
            span = find_span(src, sym)
            if span is None:
                touched.append(f'{sym} (not found before this commit)')
                continue
            if any(a <= span[1] and b >= span[0] for a, b in ranges):
                touched.append(sym)
        if touched:
            hits.append((sha, subject, touched))
    return hits


def cmd_report(rows, target):
    total = 0
    for row in rows:
        hits = check_row(row, target)
        if not hits:
            continue
        total += len(hits)
        print(f"\n{row['path']}  (fork: {row['fork']}; reviewed at {row['reviewed']})")
        for sha, subject, syms in hits:
            print(f"  {sha[:8]} {subject}")
            print(f"           touches: {', '.join(syms)}")
    if total:
        print(f"\n{total} upstream change(s) to code the fork replaces.")
        print("For each: port it to the fork replacement, or decide it does not apply.")
        print("Then: python3 scripts/fork/drift.py --bump <upstream file> --to <ref>")
        return 1
    print(f"No upstream drift in {len(rows)} tracked replacement(s) up to {target}.")
    return 0


def cmd_check(rows, target):
    bad = 0
    for row in rows:
        src = git('show', f"{target}:{row['path']}", check=False)
        if src is None:
            print(f"{row['path']}: not in {target}")
            bad += 1
            continue
        if git('rev-parse', '--verify', '--quiet', f"{row['reviewed']}^{{commit}}", check=False) is None:
            print(f"{row['path']}: Reviewed at `{row['reviewed']}` is not a commit")
            bad += 1
        for sym in row['symbols']:
            if sym != '*' and find_span(src, sym) is None:
                print(f"{row['path']}: `{sym}` not found in {target}")
                bad += 1
    if not bad:
        print(f"All {len(rows)} rows resolve in {target}.")
    return 1 if bad else 0


def cmd_bump(lines, rows, paths, to, notes_path):
    sha = git('rev-parse', '--short=8', to).strip()
    n = 0
    for row in rows:
        if paths is not None and row['path'] not in paths:
            continue
        cells = lines[row['line']].strip().strip('|').split('|')
        cells[3] = f' `{sha}` '
        lines[row['line']] = '|' + '|'.join(cells) + '|'
        n += 1
    if paths is not None and n == 0:
        print(f"No row for {', '.join(paths)}")
        return 1
    notes_path.write_text('\n'.join(lines))
    print(f"Bumped {n} row(s) to {sha}. Stage FORK_NOTES.md with your fix.")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--target', default='upstream/main', help='upstream ref to check up to')
    ap.add_argument('--check', action='store_true', help='check every row still resolves')
    ap.add_argument('--bump', nargs='+', metavar='PATH', help='mark rows for these upstream files reviewed')
    ap.add_argument('--bump-all', action='store_true', help='mark every row reviewed')
    ap.add_argument('--to', default=None, help='ref to bump to (default: --target)')
    a = ap.parse_args()

    notes_path = root() / NOTES
    lines, rows = read_rows(notes_path.read_text())
    if not rows:
        print(f"No rows under '{SECTION}' in {NOTES}.")
        return 0
    if a.bump or a.bump_all:
        return cmd_bump(lines, rows, None if a.bump_all else a.bump, a.to or a.target, notes_path)
    if a.check:
        return cmd_check(rows, a.target)
    return cmd_report(rows, a.target)


if __name__ == '__main__':
    sys.exit(main())
