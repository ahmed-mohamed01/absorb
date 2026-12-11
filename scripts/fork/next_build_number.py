#!/usr/bin/env python3
"""Next Lectern build number for a release.

Lectern keeps upstream's version name and numbers its own builds as
upstream's build number x 100 plus a counter: upstream 312 gives 31201,
31202 and so on, and the next upstream sync (313) starts again at 31301.
Android only installs an update with a higher build number, and the app's
update check compares the build in the tag, so the numbers must only grow.

    python3 scripts/fork/next_build_number.py <version> <upstream build> < tags

reads the repo's release tags (one per line, like v1.15.1-31201) on stdin and
prints the next build number for <version> at <upstream build>.
"""

import re
import sys

PER_UPSTREAM_BUILD = 100


def next_build(version, base, tags):
    first = base * PER_UPSTREAM_BUILD + 1
    last = base * PER_UPSTREAM_BUILD + PER_UPSTREAM_BUILD - 1
    tag = re.compile(rf"^v{re.escape(version)}-(\d+)$")
    used = [
        int(m.group(1))
        for t in tags
        if (m := tag.match(t.strip())) and first <= int(m.group(1)) <= last
    ]
    n = max(used) + 1 if used else first
    if n > last:
        raise SystemExit(
            f"All {PER_UPSTREAM_BUILD - 1} Lectern builds on upstream build {base} "
            "are used: sync upstream or bump the build number first."
        )
    return n


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    version, base = sys.argv[1], int(sys.argv[2])
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or base <= 0:
        raise SystemExit(f"Bad version {version!r} or build {base}")
    print(next_build(version, base, sys.stdin.read().splitlines()))


if __name__ == "__main__":
    main()
