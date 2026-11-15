#!/usr/bin/env python3
"""Merge surface of the Absorb fork: fork lines inside upstream-owned files.

    python3 scripts/fork/surface.py            # table for HEAD, worst first
    python3 scripts/fork/surface.py --staged   # what the staged commit changes
    python3 scripts/fork/surface.py --staged --gate MSGFILE
        # commit-msg gate: refuse a commit that grows the surface unless the
        # message has a `Fork-Surface: <reason>` trailer

An upstream-owned file is one that exists at the merge base with upstream
and is not under a `fork/` folder. Deleted or rewritten upstream lines count
most: every upstream edit to them is a conflict.
"""

import argparse
import re
import subprocess
import sys

# Growth allowed per file before a commit needs a Fork-Surface trailer:
# fork lines in all (added + deleted), and deleted upstream lines alone.
MAX_TOTAL_GROWTH = 10
MAX_DELETED_GROWTH = 2
NOT_UPSTREAM = re.compile(r'(^|/)fork/|^FORK_NOTES\.md$|^FORK_AUDIT\.md$|^AGENTS\.md$|^CLAUDE\.md$')
TRAILER = re.compile(r'^Fork-Surface:\s*\S', re.I | re.M)


def git(*args, check=True):
    r = subprocess.run(['git', *args], capture_output=True, text=True)
    if check and r.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout if r.returncode == 0 else None


def upstream_base():
    for ref in ('upstream/main', 'main'):
        if git('rev-parse', '--verify', '--quiet', ref, check=False):
            base = git('merge-base', 'HEAD', ref, check=False)
            if base:
                return base.strip(), ref
    return None, None


def numstat(base, *spec):
    out = git('diff', '--numstat', '--no-renames', *spec, base, check=False) or ''
    res = {}
    for line in out.strip().split('\n'):
        if not line.strip():
            continue
        a, d, path = line.split('\t', 2)
        if a == '-':  # binary
            continue
        res[path] = (int(a), int(d))
    return res


def upstream_owned(base, paths):
    if not paths:
        return set()
    out = git('ls-tree', '-r', '--name-only', base, '--', *paths, check=False) or ''
    return {p for p in out.split('\n') if p and not NOT_UPSTREAM.search(p)}


def head_surface(base):
    stats = git('diff', '--numstat', '--no-renames', base, 'HEAD', check=False) or ''
    res = {}
    for line in stats.strip().split('\n'):
        if not line.strip():
            continue
        a, d, path = line.split('\t', 2)
        if a != '-':
            res[path] = (int(a), int(d))
    owned = upstream_owned(base, list(res))
    return {p: v for p, v in res.items() if p in owned}


def staged_growth(base):
    staged = (git('diff', '--cached', '--name-only', '--no-renames', check=False) or '').split()
    owned = upstream_owned(base, staged)
    if not owned:
        return []
    before = {}
    for p in owned:
        out = git('diff', '--numstat', '--no-renames', base, 'HEAD', '--', p, check=False) or ''
        a, d = (0, 0)
        if out.strip():
            x = out.split('\t')
            a, d = int(x[0]), int(x[1])
        before[p] = (a, d)
    after = numstat(base, '--cached')
    rows = []
    for p in sorted(owned):
        a0, d0 = before[p]
        a1, d1 = after.get(p, (0, 0))
        rows.append((p, a0, d0, a1, d1))
    return rows


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--staged', action='store_true')
    ap.add_argument('--gate', metavar='MSGFILE')
    a = ap.parse_args()

    base, ref = upstream_base()
    if base is None:
        print('surface: no upstream/main or main ref; skipped', file=sys.stderr)
        return 0

    if not a.staged:
        rows = head_surface(base)
        ta = sum(v[0] for v in rows.values())
        td = sum(v[1] for v in rows.values())
        print(f'Merge surface vs {ref} ({base[:8]}): {len(rows)} upstream files, +{ta} / -{td}')
        for p, (ad, de) in sorted(rows.items(), key=lambda kv: -(kv[1][0] + kv[1][1])):
            print(f'  +{ad:<5} -{de:<5} {p}')
        return 0

    rows = staged_growth(base)
    grew = [(p, a0, d0, a1, d1) for p, a0, d0, a1, d1 in rows
            if (a1 + d1) - (a0 + d0) > MAX_TOTAL_GROWTH or (d1 - d0) > MAX_DELETED_GROWTH]
    if not a.gate:
        for p, a0, d0, a1, d1 in rows:
            print(f'  {p}: +{a0}/-{d0} -> +{a1}/-{d1}')
        return 0
    if not grew:
        return 0
    msg = open(a.gate, encoding='utf-8').read()
    if TRAILER.search(msg):
        return 0
    print('This commit grows the fork\'s changes inside upstream files:', file=sys.stderr)
    for p, a0, d0, a1, d1 in grew:
        print(f'  {p}: +{a0}/-{d0} -> +{a1}/-{d1}', file=sys.stderr)
    print(f'Allowed per file: {MAX_TOTAL_GROWTH} more fork lines, {MAX_DELETED_GROWTH} more deleted upstream lines.', file=sys.stderr)
    print('Move the code into a fork file and leave a one-line hook (see AGENTS.md, "Merge surface").', file=sys.stderr)
    print('If it truly cannot move, add a trailer to the commit message: Fork-Surface: <why>', file=sys.stderr)
    return 1


if __name__ == '__main__':
    sys.exit(main())
