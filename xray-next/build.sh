#!/bin/sh
# Builds ./xray from the official Xray-core v1.250803.0 source plus xlite.patch.
set -e
cd "$(dirname "$0")"
here=$PWD
work=$(mktemp -d)
trap 'chmod -R u+w "$work"; rm -rf "$work"' EXIT
mod=github.com/xtls/xray-core@v1.250803.0
export GOTOOLCHAIN=go1.24.7
dir=$(cd "$work" && go mod download -json "$mod" | sed -n 's/^\t"Dir": "\(.*\)",*$/\1/p')
cp -r "$dir" "$work/src"
chmod -R u+w "$work/src"
cd "$work/src"
git init -q . && git apply "$here/xlite.patch"
[ "$1" = test ] && go test -skip TestToCidrList ./common/zsplice ./common/retry ./proxy/vless/... ./transport/internet ./infra/conf
CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=7 go build -buildvcs=false -trimpath \
	-ldflags "-s -w -buildid=" -o "$here/xray" ./main
sha256sum "$here/xray"
