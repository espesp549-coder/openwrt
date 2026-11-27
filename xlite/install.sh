#!/bin/sh
# XLite installer / updater for OpenWrt 22.03+ (nftables)
#   wget -O- https://github.com/espesp549-coder/openwrt/releases/download/xlite/install.sh | sh
#   (github.com blocked:  wget -O- https://cdn.jsdelivr.net/gh/espesp549-coder/openwrt@dist/xlite/install.sh | sh)
# Installs the LuCI page (Services > XLite), the service and the xray core with the zero-copy download.
# Settings and servers in /etc/config/xlite are kept on update. v2rayA is left alone until you
# press "connect" in XLite (then it is stopped and disabled; "xlite uninstall" brings it back).
REPO='espesp549-coder/openwrt'
TAG='xlite'
VERSION='1.1.6'
BUILD='1'
# Where the files are: GitHub first, then the mirror branch "dist" of the same repo through jsDelivr (and GitHub raw), for
# networks that block github.com. XLITE_BASE=<url> forces one place. Every file is checked by sha256 whatever the place.
if [ -n "${XLITE_BASE:-}" ]; then BASES="$XLITE_BASE"
else BASES="https://github.com/$REPO/releases/download/$TAG https://cdn.jsdelivr.net/gh/$REPO@dist/$TAG https://fastly.jsdelivr.net/gh/$REPO@dist/$TAG https://gcore.jsdelivr.net/gh/$REPO@dist/$TAG https://raw.githubusercontent.com/$REPO/dist/$TAG"; fi
SHARE=/usr/share/xlite
# The whole install is one function, called on the last line: a download of this script cut half way (wget | sh)
# runs nothing at all. Every file is checked (sha256, not optional), unpacked aside, checked again, the installed
# files saved, then each new file copied next to its place and renamed over it; any failure on the way puts the
# saved files and settings back (rollback), and the release file (what the page and updates read) is written last

say() { echo "[XLite] $*"; }
die() { echo "[XLite] خطأ: $*"; exit 1; }
# the lab's fault points (XLITE_FAIL_AT=name): never set on a router
failpoint() { [ "${XLITE_FAIL_AT:-}" != "$1" ]; }

fetch() {   # url file
	if command -v curl > /dev/null 2>&1; then curl -fsSL --retry 1 --connect-timeout 10 -m 300 -o "$2" "$1"
	else wget -q -T 20 -O "$2" "$1"; fi
}

# a release file from the first place that has it (and, when "sums" is given, whose sha256 matches: a stale mirror
# is skipped, it is not a reason to stop)
fetch_rel() {   # name file [sums]
	for b in $BASES; do
		rm -f "$2"
		fetch "$b/$1" "$2" && [ -s "$2" ] || continue
		[ -z "${3:-}" ] && return 0
		want=$(awk -v f="$1" '$2 == f || $2 == "*" f {print $1}' "$TMP/sha256sums")
		[ -n "$want" ] && [ "$(sha256sum "$2" | cut -d' ' -f1)" = "$want" ] && return 0
		say "$b: الملف مو مطابق، أجرب مكان ثاني"
	done
	return 1
}

main() {
TMP=$(mktemp -d /tmp/xlite-inst.XXXXXX) || exit 1
trap 'rm -rf "$TMP"' EXIT
[ -f /etc/openwrt_release ] || die "هذا مو OpenWrt"
command -v nft > /dev/null 2>&1 || die "nftables مو موجود: XLite يحتاج OpenWrt 22.03 أو أحدث"
command -v ucode > /dev/null 2>&1 || die "ucode مو موجود: XLite يحتاج OpenWrt 22.03 أو أحدث"

if command -v opkg > /dev/null 2>&1; then PM=opkg
elif command -v apk > /dev/null 2>&1; then PM=apk
else die "ما لكيت opkg ولا apk"; fi

have_pkg() {
	if [ $PM = opkg ]; then opkg status "$1" 2>/dev/null | grep -q '^Status:.* installed'
	else apk info -e "$1" > /dev/null 2>&1; fi
}

updated=0
pkg_install() {
	if [ $updated = 0 ]; then
		say "تحديث قوائم الحزم..."
		if [ $PM = opkg ]; then opkg update > "$TMP/pm.log" 2>&1; else apk update > "$TMP/pm.log" 2>&1; fi
		updated=1
	fi
	if [ $PM = opkg ]; then opkg install "$@" >> "$TMP/pm.log" 2>&1; else apk add "$@" >> "$TMP/pm.log" 2>&1; fi
}

# what XLite needs (most of it is already there with LuCI and fw4)
need=""
for p in ucode-mod-fs ucode-mod-uci rpcd-mod-ucode kmod-nft-tproxy curl ca-bundle; do
	have_pkg "$p" || need="$need $p"
done
ip -V 2>&1 | grep -q iproute2 || need="$need ip-full"
missing=""
if [ -n "$need" ]; then
	say "تنصيب المتطلبات:$need"
	for p in $need; do
		pkg_install "$p" || missing="$missing $p"
	done
fi
for p in ucode-mod-fs ucode-mod-uci rpcd-mod-ucode; do
	case " $missing " in *" $p "*) die "ما انصب $p (شوف الإنترنت أو مستودع الحزم)";; esac
done
# optional: the DNS guard asks the core's DNS itself with it (OpenWrt 24.10 and later). Not in 22.03 / 23.05: nslookup,
# trusted only once it got an answer from the working core
have_pkg ucode-mod-socket || pkg_install ucode-mod-socket || say "(ucode-mod-socket مو موجود بهالإصدار: فحص DNS النواة يكون بـ nslookup)"
TPROXY=1
case " $missing " in *" kmod-nft-tproxy "*)
	TPROXY=0
	say "تنبيه: kmod-nft-tproxy ما انصب، فالتحويل يكون redirect (TCP بس) لحد ما ينصب"
	command -v mx2000-kmods > /dev/null 2>&1 && say "على MX2000: شغّل mx2000-kmods ثم opkg install kmod-nft-tproxy";;
esac

# the tool
say "تنزيل XLite $VERSION..."
command -v sha256sum > /dev/null 2>&1 || die "sha256sum مو موجود: ما أنصب ملفات ما أكدر أتحقق منها"
fetch_rel sha256sums "$TMP/sha256sums" || die "التنزيل فشل (sha256sums): لا GitHub ولا المرايا"
fetch_rel xlite.tar.gz "$TMP/xlite.tar.gz" sums || die "التنزيل فشل (الإنترنت؟ أو الملف تالف في كل الأماكن)"
check() {   # file asset-name (no sum for it, or a different one: refused)
	want=$(awk -v f="$2" '$2 == f || $2 == "*" f {print $1}' "$TMP/sha256sums")
	[ -n "$want" ] && [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$want" ]
}
check "$TMP/xlite.tar.gz" xlite.tar.gz || die "الملف المنزل تالف (sha256)"

# unpacked aside first, and checked there: the shell scripts parse, the page's backend loads
ST=$TMP/stage; mkdir -p $ST
tar -xzf "$TMP/xlite.tar.gz" -C $ST && failpoint stage || die "ما كدرت أفك الملفات (المساحة بـ /tmp؟)"
for f in usr/bin/xlite etc/init.d/xlite; do [ -s "$ST/$f" ] && sh -n "$ST/$f" || die "ملف ناقص أو تالف: /$f"; done
ucode -L $ST/usr/share/ucode -e "loadfile('$ST/usr/share/rpcd/ucode/xlite.uc');" > $TMP/check.log 2>&1 && failpoint check || die "الواجهة الجديدة ما تشتغل: $(head -n 2 $TMP/check.log)"
# room on the flash for the new files (the old ones are replaced one by one: their room comes back)
need=$(du -sk $ST | awk '{print $1}'); free=$(df -k / 2>/dev/null | awk 'NR == 2 {print $4 + 0}')
[ "${free:-0}" -gt $(( need / 2 + 512 )) ] && failpoint space || die "المساحة ما تكفي: تحتاج تقريباً $(( need / 1024 + 1 )) ميجا"
# what is there now, saved in RAM for the rollback: the installed files and the settings
: > $TMP/old.list
for f in $(cat $SHARE/files 2>/dev/null) $SHARE/release $SHARE/files $SHARE/bin/core.sum; do [ -f "$f" ] && echo "$f" >> $TMP/old.list; done
while read -r f; do mkdir -p "$TMP/old$(dirname "$f")" && cp -p "$f" "$TMP/old$f" || die "ما كدرت أحفظ النسخة القديمة ($f): ما بدّلت شي"; done < $TMP/old.list
[ -f /etc/config/xlite ] && cp -p /etc/config/xlite $TMP/config.old
rollback() {   # $1 = what failed
	say "صار خطأ ($1): أرجّع النسخة القديمة"
	for f in $(cat $TMP/new.list 2>/dev/null); do rm -f "$f.xlnew"; grep -qx "$f" $TMP/old.list || rm -f "$f"; done
	rm -f $SHARE/release.xlnew
	(cd $TMP/old 2>/dev/null && find . -type f | sed 's|^\.||') | while read -r f; do cp -p "$TMP/old$f" "$f.xlnew" && mv -f "$f.xlnew" "$f"; done
	[ -f $TMP/config.old ] && cp -p $TMP/config.old /etc/config/xlite
	[ -n "$CORE_BAK" ] && [ -s "$CORE_BAK" ] && { rm -f $SHARE/bin/xray $SHARE/bin/xray.gz; cp -p "$CORE_BAK" "$CORE_BAK_TO"; }
	die "$1: رجعت النسخة القديمة كما هي"
}

# the core: the zero-copy xray if the router already has one (the MX2000 firmware does), else ours for this CPU
ARCH=""
if [ $PM = opkg ]; then ARCH=$(opkg print-architecture 2>/dev/null | awk '$2 !~ /^(all|noarch)$/ {a = $2} END {print a}')
else ARCH=$(apk --print-arch 2>/dev/null); fi
[ -n "$ARCH" ] || ARCH=$(uname -m)
case "$ARCH" in
aarch64*|arm64*) CORE=arm64 ;;
arm_arm1176*|armv6*) CORE=armv6 ;;
arm_cortex-a*_neon*|arm_cortex-a*_vfp*|armv7*) CORE=armv7 ;;
arm*) CORE=armv5 ;;
mipsel_*|mipsle*) CORE=mipsle ;;
mips64el_*) CORE=mips64le ;;
mips64_*) CORE=mips64 ;;
mips_*|mips) CORE=mips ;;
x86_64*) CORE=amd64 ;;
i386*|i486*|i586*|i686*|x86) CORE=386 ;;
riscv64*) CORE=riscv64 ;;
loongarch64*) CORE=loong64 ;;
*) CORE="" ;;
esac

core_ok() { [ -x "$1" ] && grep -aq 'VLESS downlink splice' "$1"; }
mkdir -p $SHARE/bin
CORE_NOTE=""
if core_ok /usr/bin/xray; then
	rm -f $SHARE/bin/xray $SHARE/bin/xray.gz
	rm -rf /tmp/xlite-core
	CORE_NOTE="النواة المخففة الموجودة بالراوتر (/usr/bin/xray)"
elif [ -n "$CORE" ] && [ -z "$XLITE_SKIP_CORE" ]; then
	have=""
	[ -f $SHARE/bin/core.sum ] && have=$(cat $SHARE/bin/core.sum)
	want=$(awk -v f="xray-$CORE.gz" '$2 == f {print $1}' "$TMP/sha256sums")
	if [ -n "$want" ] && [ "$have" = "$want" ] && { [ -x $SHARE/bin/xray ] || [ -s $SHARE/bin/xray.gz ]; }; then
		CORE_NOTE="النواة المخففة ($CORE) بدون تغيير"
	else
		say "تنزيل النواة المخففة ($CORE)..."
		fetch_rel "xray-$CORE.gz" "$TMP/xray.gz" sums || die "تنزيل النواة فشل"
		check "$TMP/xray.gz" "xray-$CORE.gz" || die "النواة المنزلة تالفة (sha256)"
		gz=$(($(wc -c < "$TMP/xray.gz") / 1024))
		free=$(df -k $SHARE 2>/dev/null | awk 'NR == 2 {print $4 + 0}')
		free=${free:-0}
		old=0
		[ -f $SHARE/bin/xray ] && old=$(($(wc -c < $SHARE/bin/xray) / 1024))
		[ -f $SHARE/bin/xray.gz ] && free=$((free + $(wc -c < $SHARE/bin/xray.gz) / 1024))
		# the running core keeps its space on the flash until it stops, even once deleted: when the new core needs
		# that space, XLite stops for the swap (a few seconds; the restart below brings it back). Unpacking into the
		# space it still held ran out of room, and the router was left with no core at all
		raw=$((gz * 4 + 2048)); small=$((gz + 1024))
		if { { [ $free -le $raw ] && [ $((free + old)) -gt $raw ]; } || { [ $free -le $small ] && [ $((free + old)) -gt $small ]; }; } &&
			[ $old -gt 0 ] && pidof xray > /dev/null 2>&1; then
			say "XLite يوكف ثواني حتى تتبدل النواة (المساحة ضيقة)"
			/etc/init.d/xlite stop > /dev/null 2>&1
			sleep 2
		fi
		free=$((free + old))
		# the old core kept in RAM for the rollback, when RAM has room for it (16 MB left over)
		CORE_BAK=""; ma=$(awk '/^MemAvailable/ {print $2}' /proc/meminfo 2>/dev/null)
		for f in $SHARE/bin/xray $SHARE/bin/xray.gz; do
			[ -f $f ] && [ "${ma:-0}" -gt $(( $(wc -c < $f) / 1024 + 16384 )) ] && cp -p $f $TMP/core.bak && { CORE_BAK=$TMP/core.bak; CORE_BAK_TO=$f; }
		done
		rm -f $SHARE/bin/xray $SHARE/bin/xray.gz
		# the old core unpacked in RAM (a compressed one): the new one is unpacked there at the next start
		rm -rf /tmp/xlite-core
		if [ $free -gt $raw ] && gzip -dc "$TMP/xray.gz" > $SHARE/bin/xray && chmod 755 $SHARE/bin/xray; then
			CORE_NOTE="النواة المخففة ($CORE) على الذاكرة"
		elif rm -f $SHARE/bin/xray; [ $free -gt $small ] && cp "$TMP/xray.gz" $SHARE/bin/xray.gz; then
			# small flash (or unpacking it ran out of room): kept compressed, unpacked to RAM at each start
			CORE_NOTE="النواة المخففة ($CORE) مضغوطة، تنفك على الرام وقت التشغيل (الذاكرة صغيرة)"
		elif rm -f $SHARE/bin/xray.gz; [ -x /usr/bin/xray ]; then
			CORE_NOTE="ماكو مساحة للنواة المخففة: يستخدم /usr/bin/xray العادية (بدون zero-copy)"
		else
			die "ماكو مساحة للنواة (تحتاج تقريباً $((gz / 1024 + 1)) ميجا)"
		fi
		# the new core runs on this CPU (its version answers), else the old one back
		if [ -x $SHARE/bin/xray ]; then nc=$SHARE/bin/xray; else nc=$TMP/xray.try; gzip -dc $SHARE/bin/xray.gz > $nc 2>/dev/null && chmod 755 $nc; fi
		if ! "$nc" version 2>/dev/null | grep -q Xray || ! failpoint core; then
			rm -f $SHARE/bin/xray $SHARE/bin/xray.gz
			[ -n "$CORE_BAK" ] && cp -p "$CORE_BAK" "$CORE_BAK_TO"
			die "النواة الجديدة ما تشتغل على هالمعالج: رجعت القديمة"
		fi
		rm -f $TMP/xray.try
		echo "$want" > $SHARE/bin/core.sum
	fi
elif [ -x /usr/bin/xray ]; then
	CORE_NOTE="المعالج ($ARCH) ما عنده نواة مخففة: يستخدم /usr/bin/xray العادية"
else
	die "ماكو نواة xray لهذا المعالج ($ARCH): نصب xray-core أول"
fi

# files (the list is kept for "xlite uninstall"): each one copied next to its place (.xlnew), then all renamed over
# the old ones; a failure on the way: the old ones back
(cd $ST && find . -type f | sed 's|^\.||') > "$TMP/new.list"
n=0; half=$(( $(wc -l < $TMP/new.list) / 2 ))
while read -r f; do
	mkdir -p "$(dirname "$f")" && cp -p "$ST$f" "$f.xlnew" || rollback "نسخ $f"
	n=$((n + 1)); [ $n = $half ] && { failpoint copy || rollback "نسخ (lab)"; }
done < $TMP/new.list
n=0
while read -r f; do
	mv -f "$f.xlnew" "$f" || rollback "تبديل $f"
	n=$((n + 1)); [ $n = $half ] && { failpoint mv || rollback "تبديل (lab)"; }
done < $TMP/new.list
chmod 755 /usr/bin/xlite /etc/init.d/xlite
# the page files carry the version in their name (browsers never keep an old page): the old ones go now, after the
# new ones are in place (a failed update kept a working page)
for f in /www/luci-static/resources/xlite/ui_*.js; do [ -f "$f" ] && ! grep -qx "$f" $TMP/new.list && rm -f "$f"; done
cp "$TMP/new.list" $SHARE/files

# settings: add what is missing, keep the rest
[ -f /etc/config/xlite ] || : > /etc/config/xlite
uci -q get xlite.main > /dev/null || uci -q set xlite.main=xlite
while IFS='=' read -r k v; do
	case "$k" in ''|\#*) continue ;; esac
	uci -q get "xlite.main.$k" > /dev/null || uci -q set "xlite.main.$k=$v"
done < $SHARE/defaults
# game mode (all of a game on the fastest line, and a game held on the steadiest one) is optional from 1.0.73:
# it was on by default before, so it goes off once on every router; switched on again by hand, it stays on
if [ -z "$(uci -q get xlite.main.games_optin)" ]; then
	uci -q set xlite.main.bond_games=0; uci -q set xlite.main.smart_games=0; uci -q set xlite.main.games_optin=1
fi
# Smart Mux (pages and pictures of the big sites in one shared connection) is optional from 1.0.89: it was on by
# default, and it kept them off the zero-copy download, on one connection that a single lost packet holds up for all
# of them, while the ready connections ("warm") already spare the handshakes it was there for. Off once on every
# router; switched on again by hand, it stays on
if [ -z "$(uci -q get xlite.main.smux_optin)" ]; then
	uci -q set xlite.main.smart_mux=0; uci -q set xlite.main.smux_optin=1
fi
# redirect only while the tproxy module is missing (marked, so it goes back to tproxy once it is there);
# a redirect chosen by hand is kept
if [ $TPROXY = 0 ]; then
	[ "$(uci -q get xlite.main.impl)" = redirect ] || { uci -q set xlite.main.impl=redirect; uci -q set xlite.main.impl_auto=1; }
elif [ "$(uci -q get xlite.main.impl_auto)" = 1 ]; then
	uci -q set xlite.main.impl=tproxy; uci -q delete xlite.main.impl_auto
	say "kmod-nft-tproxy موجود: رجع التحويل tproxy (TCP + UDP)"
fi
uci -q commit xlite && failpoint uci || rollback "حفظ الإعدادات"
# the release (what the page and "xlite update" read): written last, once everything else is in place
printf 'REPO=%s\nTAG=%s\nVERSION=%s\nBUILD=%s\n' "$REPO" "$TAG" "$VERSION" "$BUILD" > $SHARE/release.xlnew && failpoint release &&
	mv -f $SHARE/release.xlnew $SHARE/release || rollback "ملف الإصدار"

# an old hand fix (v1.0) appended an export line to lib.uc; it breaks the new one: take it out, then
# check that the backend compiles before LuCI uses it
sed -i '/^export { parse_link, outbound, xray_config, nft_rules, nft_redirect };$/d' /usr/share/ucode/xlite/lib.uc
ucode -L /usr/share/ucode -e "loadfile('/usr/share/rpcd/ucode/xlite.uc');" > /tmp/xlite-check.log 2>&1 || echo "تحذير: $(head -n 3 /tmp/xlite-check.log)"
/etc/init.d/xlite enable
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
/etc/init.d/rpcd restart > /dev/null 2>&1
sleep 1

# bonding held back by the old version: the new one gets its own try
rm -f /tmp/xlite/bond_hold
if [ "$(uci -q get xlite.main.enabled)" = 1 ]; then
	/etc/init.d/xlite restart
	say "XLite اشتغل من جديد"
fi
say "تم: XLite $VERSION"
say "$CORE_NOTE"
if [ -z "$XLITE_UPDATE" ]; then
	say "افتح LuCI: Services ← XLite، ضيف رابط السيرفر، ودوس الزر حتى يصير متصل."
	[ -x /etc/init.d/v2raya ] && say "v2rayA يبقى شغال لحد ما تدوس متصل بـ XLite (ساعتها ينطفي وحده)."
fi
exit 0
}
main "$@"
