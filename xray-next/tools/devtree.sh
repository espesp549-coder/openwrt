#!/bin/bash
# devtree.sh <dir>: a working tree for changing the core. HEAD = official v1.250803.0 + 1-xray-mod.patch (committed),
# 2-warm.patch staged on top. After changing it:
#   cd <dir> && git add -A && git diff --cached --binary > <xray-next>/2-warm.patch
# then build with build.sh (never a plain go build: it misses the overlay).
set -e
here=$(cd "$(dirname "$0")/.." && pwd); d=${1:?usage: devtree.sh <dir>}
[ -e "$d" ] && { echo "$d exists"; exit 1; }
export GOTOOLCHAIN=go1.24.7
m=$(cd "$(mktemp -d)" && go mod download -json github.com/xtls/xray-core@v1.250803.0 | sed -n 's/^\t"Dir": "\(.*\)",*$/\1/p')
cp -r "$m" "$d"; chmod -R u+w "$d"; cd "$d"
git init -q .; git add -A; git -c user.name=x -c user.email=x@x commit -qm official
git apply --binary "$here/1-xray-mod.patch"; git add -A; git -c user.name=x -c user.email=x@x commit -qm owner
git apply --binary "$here/2-warm.patch"; git add -A
echo "ready: $d (git diff --cached = 2-warm.patch)"
