#!/bin/bash
# Builds ./xray from the official Xray-core v1.250803.0 source plus 1-xray-mod.patch (the running build)
# and 2-warm.patch (faster browsing, less CPU; see README.md).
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
git init -q . && git apply --binary "$here/1-xray-mod.patch" && git apply "$here/2-warm.patch"
go mod download golang.org/x/crypto # mkoverlay.sh asks go for its directory, which is empty on a clean machine
# 32-bit versions of the hot crypto loops and a calmer runtime monitor, laid over Go's own files
sh "$here/overlay/mkoverlay.sh" "$here/overlay" "$work/overlay"
arm() { # goindex=0: go ignores an overlay on module files otherwise
	GODEBUG=goindex=0 CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=7 go "$1" -overlay "$work/overlay/overlay.json" -trimpath "${@:2}"
}
if [ "$1" = test ]; then
	go test ./common/zsplice ./common/retry ./common/mux ./common/errors ./app/log ./proxy/vless/... ./transport/internet ./transport/internet/tcp ./transport/internet/websocket ./transport/internet/httpupgrade ./transport/internet/tls ./common/crypto
	if command -v qemu-arm >/dev/null; then
		arm test -c -o "$work/arm.test" ./common/crypto
		qemu-arm "$work/arm.test" -test.run SameAsStandard
	fi
fi
arm build -buildvcs=false -ldflags "-s -w -buildid=" -o "$here/xray" ./main
sha256sum "$here/xray"
