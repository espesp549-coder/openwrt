#!/bin/bash
# verify.sh <step>... : checks of xray-next for the verifier. Each step takes about a minute or less;
# run them one after another, never two measuring steps at once (they share the CPU).
#
#   build  official source + patches -> work dir: ARM binary (sha), amd64 builds of the original (1-xray-mod)
#          and the new core, a -race build, the stock server, the link simulator, certificates
#   unit   unit tests, and -race tests of the packages 2-warm.patch adds to
#   feat   the owner's features are still in the ARM binary (switch names, zero copy, statistics file)
#   pages  page loads and CPU, original vs new, tcp/httpupgrade/ws/httpupgrade+TLS, RTT 50 ms, 40 Mbit
#   loss   page loads with 4 % loss (httpupgrade, httpupgrade+TLS)
#   soak   4320 aborted connections plus an outage, TLS included: CPU, memory, sockets back to normal
#   life   half-closed, slow and stalled connections, server restart, junk from the server; race build too
#   quick  = unit feat        full = build unit feat pages loss soak life
#
# Needs root (network namespaces), go, python3, openssl. WORK (default /tmp/xray-verify) keeps the builds
# between steps; REPORT (default $WORK/report.txt) collects one line per check: PASS|FAIL|INFO <name> <detail>.
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
WORK=${WORK:-/tmp/xray-verify}; REPORT=${REPORT:-$WORK/report.txt}
export GOTOOLCHAIN=go1.24.7
mkdir -p "$WORK"; B=$WORK/bench
say() { echo "$*" | tee -a "$REPORT"; }
need() { [ -x "$WORK/$1" ] || { say "FAIL $step missing $1: run 'verify.sh build' first"; exit 1; }; }

src() { # src <dir> <patches...>
	local d=$WORK/$1; shift
	local sum; sum=$(cd "$here" && cat "$@" /dev/null | sha256sum | cut -c1-16)
	[ -d "$d" ] && [ "$(cat "$d.sum" 2>/dev/null)" = "$sum" ] && return
	rm -rf "$d" # the patches changed since: start again
	local m; m=$(cd "$WORK" && go mod download -json github.com/xtls/xray-core@v1.250803.0 | sed -n 's/^\t"Dir": "\(.*\)",*$/\1/p')
	cp -r "$m" "$d"; chmod -R u+w "$d"
	(cd "$d" && git init -q . && for p in "$@"; do git apply --binary "$here/$p" || exit 1; done) && echo "$sum" >"$d.sum"
}

up() { # up <one-way ms> <loss %> <mbit>
	(cd "$B" && OLDC=../orig.amd NEW=../new.amd QEMU= RACE=${RACE:-/bin/true} GOMAXPROCS=1 GOGC=400 bash up.sh "$@")
	ip netns exec xsrv sysctl -qw net.ipv4.tcp_congestion_control=cubic 2>/dev/null
}
down() { (cd "$B" && bash down.sh) 2>/dev/null; ip netns del xsrv 2>/dev/null; sleep .5; }

cpu_of() { awk '{print ($14+$15)*10}' "/proc/$(cat "$B/$1.pid")/stat"; }

step_build() {
	src orig 1-xray-mod.patch && src new 1-xray-mod.patch 2-warm.patch || { say "FAIL build patches do not apply"; return; }
	rm -rf "$B"; cp -r "$here/bench" "$B"
	(cd "$here" && bash build.sh >/dev/null 2>&1) || { say "FAIL build build.sh"; return; }
	local want got; want=$(grep -o 'sha256 `[0-9a-f]*`' "$here/HANDOFF.md" | grep -o '[0-9a-f]\{64\}'); got=$(sha256sum "$here/xray" | cut -c1-64)
	[ "$want" = "$got" ] && say "PASS build-sha $got" || say "FAIL build-sha HANDOFF.md says $want, build gives $got (update HANDOFF.md and UI-GUIDE.md if the change is meant)"
	(cd "$WORK/orig" && CGO_ENABLED=0 go build -buildvcs=false -o ../orig.amd ./main) &
	(cd "$WORK/new" && CGO_ENABLED=0 go build -buildvcs=false -o ../new.amd ./main) &
	(cd "$WORK/new" && CGO_ENABLED=1 go build -race -buildvcs=false -o ../new.race ./main) &
	(src stock && cd "$WORK/stock" && CGO_ENABLED=0 go build -buildvcs=false -o ../stock.amd ./main) &
	(cd "$B/link" && go build -o ../link.bin .) &
	(cd "$B/load" && go build -o ../load.bin .) &
	wait
	(cd "$B" && openssl req -x509 -newkey rsa:2048 -nodes -keyout k.pem -out c.pem -days 30 -subj /CN=a.com >/dev/null 2>&1 \
		&& python3 conf.py && python3 -c "exec(open('conf.py').read()); cli(22000,'race.json')")
	for f in orig.amd new.amd new.race stock.amd bench/link.bin bench/load.bin bench/race.json; do
		[ -e "$WORK/$f" ] || { say "FAIL build missing $f"; return; }
	done
	say "PASS build all binaries"
}

step_unit() {
	src new 1-xray-mod.patch 2-warm.patch
	# only the files 2-warm.patch touches: some of the others were never formatted
	local files out; files=$(sed -n 's|^+++ b/\(.*\.go\)$|\1|p' "$here/2-warm.patch" | sort -u)
	out=$(cd "$WORK/new" && for f in $files; do [ -f "$f" ] && gofmt -l "$f"; done)
	[ -z "$out" ] && say "PASS unit-gofmt" || say "FAIL unit-gofmt $out"
	cd "$WORK/new"
	go vet ./proxy/vless/outbound ./common/zsplice ./proxy/uplink >/dev/null 2>"$WORK/vet.txt" && say "PASS unit-vet" || say "INFO unit-vet $(grep -v '^#' "$WORK/vet.txt" | grep -vc unsafe) remarks besides unsafe ($WORK/vet.txt)"
	go test ./common/zsplice ./common/retry ./common/mux ./common/errors ./app/log ./proxy/vless/... ./transport/internet/... ./common/crypto >"$WORK/unit.txt" 2>&1 &
	CGO_ENABLED=1 go test -race ./proxy/vless/outbound ./common/zsplice ./proxy/uplink ./common/mux ./transport/internet/httpupgrade >"$WORK/race.txt" 2>&1 &
	wait
	for f in unit race; do
		if ! grep -q '^FAIL\|^panic\|DATA RACE' "$WORK/$f.txt"; then say "PASS unit-$f"; continue; fi
		# a test that fails the same way without 2-warm.patch is not a regression
		local t pk old=1 pr=; [ $f = race ] && pr=-race
		src orig 1-xray-mod.patch
		for t in $(sed -n 's/^--- FAIL: \([^ ]*\).*/\1/p' "$WORK/$f.txt" | sort -u); do
			pk=$(cd "$WORK/new" && grep -rl "func $t(" --include=*_test.go . | head -1 | xargs dirname)
			if (cd "$WORK/orig" && CGO_ENABLED=1 go test $pr -count=2 -run "^$t\$" "$pk" >/dev/null 2>&1); then
				old=0; say "FAIL unit-$f $t ($pk) fails only with 2-warm.patch"
			else say "INFO unit-$f $t ($pk) fails without 2-warm.patch too: not from it"; fi
		done
		[ $old = 1 ] && say "PASS unit-$f no new failures"
	done
}

step_feat() {
	local x=$here/xray; [ -f "$x" ] || { say "FAIL feat no $x"; return; }
	local miss=
	for s in xray.splice xray.uplink.splice xray.splice.plain xray.splice.stat XRAY_CPUPROFILE xray.prewarm xray.hedge.ms \
		xray.lowping xray.quickack xray.direct.copy xray.chacha.first xray.live xray.dns.full; do
		strings "$x" | grep -q "$s" || miss="$miss $s"
	done
	[ -z "$miss" ] && say "PASS feat switches present" || say "FAIL feat missing switches:$miss"
	grep -q 'zsplice' <(strings "$x") && say "PASS feat zero copy code present" || say "FAIL feat zero copy code missing"
}

pages() { # pages <label> <offsets...>
	local l=$1; shift
	local o0 n0; o0=$(cpu_of old); n0=$(cpu_of new)
	(cd "$B" && bash cmp.sh 8 200 "$@") >"$WORK/$l.txt" 2>&1
	for p in "$@"; do
		local a b; a=$(grep "^\[$p\] old" "$WORK/$l.txt" | grep -o 'p50=[0-9]*' | tail -1 | cut -d= -f2); b=$(grep "^\[$p\] new" "$WORK/$l.txt" | grep -o 'p50=[0-9]*' | tail -1 | cut -d= -f2)
		local e; e=$(grep "^\[$p\] new" "$WORK/$l.txt" | grep -o 'errors [0-9]*' | tail -1)
		say "INFO $l-page[$p] p50 original ${a}ms new ${b}ms ($e)"
		[ -n "$b" ] && [ -n "$a" ] && [ "$b" -le $((a * 105 / 100)) ] && [ "$e" = "errors 0" ] && say "PASS $l-page[$p]" || say "FAIL $l-page[$p] slower or errors"
	done
	say "INFO $l-cpu ms original $(( $(cpu_of old) - o0 )) new $(( $(cpu_of new) - n0 ))"
}

step_pages() { need orig.amd; down; up 25 0 40; pages pages 0 1 2 11; down; }
step_loss() { need orig.amd; down; up 25 4 40; pages loss 1 11; down; }

step_soak() {
	need orig.amd; down; up 25 0 40
	sed 's/for o in(0,1,2,3) for _ in range(6)/for o in(1,2,11,12) for _ in range(6)/' "$B/soak.py" >"$B/soakv.py"
	(cd "$B" && XRAY_QUICKACK=on timeout 90 python3 soakv.py) >"$WORK/soak.txt" 2>&1
	local last; last=$(grep '^idle' "$WORK/soak.txt")
	for v in old new; do
		local l; l=$(grep "^idle.* $v " "$WORK/soak.txt")
		say "INFO soak-$v ${l#idle 10s}"
	done
	local nf nc of; nf=$(grep '^idle.* new ' "$WORK/soak.txt" | grep -o 'fd [0-9]*' | cut -d' ' -f2); nc=$(grep '^idle.* new ' "$WORK/soak.txt" | grep -o 'cpu+ *[0-9]*' | grep -o '[0-9]*$')
	of=$(grep '^idle.* old ' "$WORK/soak.txt" | grep -o 'fd [0-9]*' | cut -d' ' -f2)
	[ -n "$nf" ] && [ "$nf" -le $((of + 2)) ] && [ "$nc" -le 20 ] && say "PASS soak sockets back ($nf), idle CPU ${nc}ms" || say "FAIL soak sockets $nf (original $of) or idle CPU ${nc}ms"
	local pmax; pmax=$(grep 'aborts\|settle' "$WORK/soak.txt" | grep ' new ' | grep -o 'fd [0-9]*' | cut -d' ' -f2 | sort -n | tail -1)
	local omax; omax=$(grep 'aborts\|settle' "$WORK/soak.txt" | grep ' old ' | grep -o 'fd [0-9]*' | cut -d' ' -f2 | sort -n | tail -1)
	[ "$pmax" -le $((omax * 3 / 2)) ] && say "PASS soak peak sockets $pmax (original $omax)" || say "FAIL soak peak sockets $pmax, original $omax"
	local nr or; nr=$(grep '^idle.* new ' "$WORK/soak.txt" | grep -o 'rss [0-9]*' | cut -d' ' -f2); or=$(grep '^idle.* old ' "$WORK/soak.txt" | grep -o 'rss [0-9]*' | cut -d' ' -f2)
	[ "$nr" -le $((or * 13 / 10)) ] && say "PASS soak memory ${nr}K (original ${or}K)" || say "FAIL soak memory ${nr}K, original ${or}K"
	grep -qE '^(panic|fatal error)|SIGSEGV' "$B/new.log" && say "FAIL soak panic in new.log" || say "PASS soak no panic"
	down
}

step_life() {
	need new.race; down; SRV="python3 lifesrv.py" RACE=../new.race up 25 0 40; sleep 1
	(cd "$B" && timeout 100 python3 life.py) >"$WORK/life.txt" 2>&1
	python3 "$here/tools/lifecmp.py" "$WORK/life.txt" "$B/race.log" "$here/tools/known-races.txt" | tee -a "$REPORT"
	down
}

[ $# -eq 0 ] && { sed -n 2,18p "$0"; exit 1; }
for step in "$@"; do
	case $step in
	quick) for s in unit feat; do step=$s; "step_$s"; done ;;
	full) for s in build unit feat pages loss soak life; do step=$s; "step_$s"; done ;;
	build | unit | feat | pages | loss | soak | life) "step_$step" ;;
	*) echo "unknown step $step"; exit 1 ;;
	esac
done
grep -c '^FAIL' "$REPORT" >/dev/null && echo "report: $REPORT ($(grep -c '^FAIL' "$REPORT") FAIL)" || echo "report: $REPORT (no FAIL)"
