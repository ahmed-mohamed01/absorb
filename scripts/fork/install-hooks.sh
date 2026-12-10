#!/usr/bin/env bash
# Install the fork's git hooks for this clone and every worktree.
#
# Hooks are copied into the shared git directory (not a working tree), so the
# checks do not depend on which branch any checkout has, and an agent's branch
# cannot weaken them. Run again after changing .githooks/ or scripts/fork/.
set -eu
top=$(git rev-parse --show-toplevel)
common=$(cd "$(git rev-parse --git-common-dir)" && pwd)
dest="$common/fork-hooks"
mkdir -p "$dest"
cp "$top"/.githooks/* "$dest"/
cp "$top"/scripts/fork/drift.py "$top"/scripts/fork/surface.py "$top"/scripts/fork/settings_gate.py "$dest"/
chmod +x "$dest"/*
git config --file "$common/config" core.hooksPath "$dest"
git config --file "$common/config" rerere.enabled true
# Worktrees may carry their own hooksPath; point them all here.
for cfg in "$common"/worktrees/*/config.worktree; do
  [ -f "$cfg" ] || continue
  if git config --file "$cfg" --get core.hooksPath >/dev/null 2>&1; then
    git config --file "$cfg" core.hooksPath "$dest"
  fi
done
echo "Fork hooks installed in $dest for this clone and its worktrees."
