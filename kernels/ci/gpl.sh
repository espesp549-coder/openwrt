# gpl.sh <out> <archive...>: every tree against the 12.06.03.00 one
set -u; O=$PWD/$1; shift; mkdir -p "$O"; B=https://archive.org/download/netgearfirmwaresgpl
mani() { (cd "$1" && find . -type f ! -path './.git/*' -print0 | sort -z | xargs -0 sha256sum | awk '{print substr($1,1,16), $2}'); }
{ echo "== reference 12.06.03.00"; bash kernels/ci/tree.sh $B/NTG9X50C_12.06.03.00-opensourcefiles.tgz ref; mani ref > ref.man; } > "$O/ref.txt" 2>&1
cat "$O/ref.txt"
if [ "${VANILLA:-}" = 1 ]; then
  git clone -q --depth 1 -b v3.18.31 https://github.com/gregkh/linux van; rm -rf van/.git
  # files that differ from vanilla, without documentation, other architectures and sound codecs nobody builds here
  mani van > van.man; sort ref.man > r.s; sort van.man > v.s
  comm -23 r.s v.s | cut -d' ' -f2- | grep -vE '^\./(Documentation|arch/(arm64|x86|mips|powerpc|sparc|s390|ia64|sh|m68k|alpha|parisc|tile|blackfin|avr32|arc|c6x|cris|frv|hexagon|m32r|metag|microblaze|mn10300|openrisc|score|um|unicore32|xtensa)|drivers/(gpu|staging|media/(usb|pci|dvb))|firmware)/' > f.txt
  tar -C ref -cf - -T f.txt | xz -T0 -9e > "$O/ref-over-vanilla.tar.xz"; (cd van && find . -type f | sort) > vl; (cd ref && find . -type f | sort) > rl; comm -23 vl rl > "$O/removed.txt"; ls -l "$O"; rm -rf van
  split -b 40M "$O/ref-over-vanilla.tar.xz" "$O/ref-over-vanilla.tar.xz." && rm "$O/ref-over-vanilla.tar.xz"
fi
for a in "$@"; do case "$a" in http*) u=$a ;; *) u=$B/$a ;; esac; n=$(basename "$u" | sed 's/-opensourcefiles.*//;s/[^A-Za-z0-9._-]/_/g;s/\.t\?gz$//;s/\.zip$//'); rm -rf t
  { echo "== $u"; if bash kernels/ci/tree.sh "$u" t; then mani t > t.man
      if cmp -s t.man ref.man; then echo "RESULT: kernel tree IDENTICAL to 12.06.03.00 ($(wc -l < t.man) files)"
      else diff -ruN --exclude=.git ref t > d.diff; echo "RESULT: $(grep -c '^diff -ruN\|^Binary' d.diff) files differ, $(grep -c '^[-+][^-+]' d.diff) lines"; grep -aE '^diff -ruN|^Binary' d.diff | awk '{print $NF=="differ"?$0:$NF}' | head -400; xz -9e < d.diff > "$O/$n.diff.xz"; fi
    fi; } > "$O/$n.txt" 2>&1; cat "$O/$n.txt"; df -h . | tail -1; done
