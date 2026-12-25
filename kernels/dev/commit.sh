#!/bin/bash
# commit.sh <from> <to>: puts results on this branch
set -eu; sudo chown -R "$(id -u)" "$1"; git config user.name github-actions; git config user.email 41898282+github-actions[bot]@users.noreply.github.com
git fetch -q --depth 1 origin xlite-gro-kernels; T=$(mktemp -d); git worktree add -q "$T" FETCH_HEAD; mkdir -p "$T/$2"; cp -r "$1/." "$T/$2/"; cd "$T"; git add -f "$2"; git commit -qm "kernels: results of run ${GITHUB_RUN_ID:-} [skip ci]" || exit 0
for i in 1 2 3 4 5 6; do git push -q origin HEAD:xlite-gro-kernels && exit 0; sleep $((RANDOM % 7 + 2)); git pull -q --rebase origin xlite-gro-kernels; done; exit 1
