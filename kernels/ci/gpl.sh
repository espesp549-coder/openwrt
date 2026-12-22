# gpl.sh <out> <archive...>: every tree against the 12.06.03.00 one
set -u; O=$PWD/$1; shift; mkdir -p "$O"; B=https://archive.org/download/netgearfirmwaresgpl
mani() { (cd "$1" && find . -type f ! -path './.git/*' -print0 | sort -z | xargs -0 sha256sum | awk '{print substr($1,1,16), $2}'); }
{ echo "== reference 12.06.03.00"; bash kernels/ci/tree.sh $B/NTG9X50C_12.06.03.00-opensourcefiles.tgz ref; mani ref > ref.man; } > "$O/ref.txt" 2>&1
cat "$O/ref.txt"
for a in "$@"; do case "$a" in http*) u=$a ;; *) u=$B/$a ;; esac; n=$(basename "$u" | sed 's/-opensourcefiles.*//;s/[^A-Za-z0-9._-]/_/g;s/\.t\?gz$//;s/\.zip$//'); rm -rf t
  { echo "== $u"; if bash kernels/ci/tree.sh "$u" t; then mani t > t.man
      if cmp -s t.man ref.man; then echo "RESULT: kernel tree IDENTICAL to 12.06.03.00 ($(wc -l < t.man) files)"
      else diff -ruN --exclude=.git ref t > d.diff; echo "RESULT: $(grep -c '^diff -ruN\|^Binary' d.diff) files differ, $(grep -c '^[-+][^-+]' d.diff) lines"; grep -aE '^diff -ruN|^Binary' d.diff | awk '{print $NF=="differ"?$0:$NF}' | head -400; diff -ruN ref/include t/include > i.diff; for d in net/core net/ipv4 net/rmnet_data net/sched kernel mm lib arch/arm/include arch/arm/mm arch/arm/kernel drivers/platform/msm/ipa scripts Makefile arch/arm/configs; do diff -ruN ref/$d t/$d; done >> i.diff; xz -9e < i.diff > "$O/$n.diff.xz"; fi
    fi; } > "$O/$n.txt" 2>&1; cat "$O/$n.txt"; df -h . | tail -1; done
