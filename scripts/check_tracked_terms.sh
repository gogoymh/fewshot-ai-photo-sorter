#!/bin/bash
# Fails when tracked files, their names, or commits on this branch still use the retired project name.
set -euo pipefail
cd "$(dirname "$0")/.."
term=$(printf '%s%s' han na)

if git grep -i -a -n -e "$term" -- .; then
  echo "tracked files still contain the retired name" >&2
  exit 1
fi

if git ls-files | grep -qi "$term"; then
  echo "a tracked path still contains the retired name" >&2
  exit 1
fi

if git ls-files | grep -q '^\.claude/'; then
  echo "the agent settings directory is still tracked" >&2
  exit 1
fi

base=""
if git show-ref --verify --quiet refs/heads/preconquer-gogoymh; then
  base=$(git merge-base HEAD preconquer-gogoymh)
elif git show-ref --verify --quiet refs/remotes/origin/preconquer-gogoymh; then
  base=$(git merge-base HEAD origin/preconquer-gogoymh)
fi

if [[ -n "$base" && "$base" != "$(git rev-parse HEAD)" ]]; then
  if git log "${base}..HEAD" --format='%s%n%b' | grep -qi "$term"; then
    echo "a new commit message still contains the retired name" >&2
    exit 1
  fi
fi

exit 0
