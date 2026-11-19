#!/usr/bin/env bash
# PreToolUse guard for Bash: agents may not skip or rewire the fork's git hooks.
# The hooks enforce AGENTS.md (FORK_NOTES listing, drift review, merge surface).
exec python3 -c '
import json, re, shlex, sys
cmd = json.load(sys.stdin).get("tool_input", {}).get("command", "") or ""

def deny(reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse",
        "permissionDecision": "deny", "permissionDecisionReason": reason}}))
    sys.exit(0)

try:
    toks = shlex.split(cmd, posix=True)
except ValueError:
    toks = cmd.split()

# Split into simple commands at shell operators.
cmds, cur = [], []
for t in toks:
    if t in (";", "&&", "||", "|", "&"):
        cmds.append(cur); cur = []
    else:
        cur.append(t)
cmds.append(cur)

TAKES_ARG = {"-m", "-F", "-c", "-C", "-t", "--message", "--file", "--author", "--date", "--cleanup", "--fixup", "--squash", "--trailer"}
for c in cmds:
    if "git" not in c:
        continue
    g = c[c.index("git") + 1:]
    if any(t == "--no-verify" for t in g):
        deny("Skipping git hooks (--no-verify) is not allowed in this repo. Fix what the hook reports; see AGENTS.md.")
    if any(re.match(r"core\.hooksPath", t) for t in g) or any("fork-hooks" in t for t in g):
        deny("Changing where git hooks come from is not allowed for agents. Ask the user.")
    if "commit" in g:
        args = g[g.index("commit") + 1:]
        skip = False
        for t in args:
            if skip:
                skip = False; continue
            if t in TAKES_ARG:
                skip = True; continue
            if re.fullmatch(r"-[a-zA-Z]+", t):
                flags = t[1:]
                # -m/-F/-C/-c take the rest as their argument
                for i, ch in enumerate(flags):
                    if ch == "n":
                        deny("git commit -n skips the hooks and is not allowed. Fix what the hook reports; see AGENTS.md.")
                    if ch in "mFCct":
                        if i == len(flags) - 1: skip = True
                        break

if re.search(r"hooksPath|\.git/fork-hooks", cmd):
    deny("Changing where git hooks come from is not allowed for agents. Ask the user.")
if re.search(r"drift\.py\b[^|;&]*--bump-all", cmd):
    deny("Bumping every drift row at once hides upstream fixes. Review each row and bump it by path.")
'
