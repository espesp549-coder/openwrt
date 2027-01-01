#!/bin/sh
# XLite installer / updater for OpenWrt 22.03+ (nftables)
#   wget -O- https://github.com/espesp549-coder/openwrt/releases/download/xlite/install.sh | sh
# Installs the LuCI page (Services > XLite), the service and the xray core with the zero-copy download.
# Settings and servers in /etc/config/xlite are kept on update. v2rayA is left alone until you
# press "connect" in XLite (it asks first, stops it while XLite is on, and starts it again after).
REPO='espesp549-coder/openwrt'
TAG='xlite'
VERSION='1.3.11'
BUILD='1'
# every file of this build: sha256, name, and the commit that holds it (jsDelivr and raw serve it from there)
FILES='f0643d38878b99db7036b4c15d3f3768641d3a73f6adb4ef6e90b47bc83e6fe5 xlite.tar.gz 4e1cd18034f8ec1d168d5943de1ae281d5de98fd
ac974cc289e62f0bdf6c36ada263a2d109b7040753add1169886d13dfb2a376f xray-386.gz 7f763503537abf18a5b01ecccbee883815db1d83
2d8b223605207306dc002474f6c1a125426207ef6498da626744f1033d43bad6 xray-amd64.gz 50596018a9ae978451ac1d1479e4034c426d8c27
5f1eecc98a35edc6b6cd1ed46e3940de76cc8695862153897fb59b31f882d831 xray-arm64.gz 8e8213a0ba19552b05ff5394d4b45612438a071c
12dd3aee1608ca2f371cb3384ff4828133396597af0784e27913426bcc917b47 xray-armv5.gz 1133523bbac2e4c842b16842d27e0bc1f70dac77
dc1db21d0d4a74116816d9d2a8d464daddfd7c679e8a8aa0cb6ce2f7da57f331 xray-armv6.gz 09c31048f906b69ee867a0834530ac74305fa7e7
d36a0447b7622d099e39ce89504d040f03f3eb3df328672728ebf807285db6d8 xray-armv7.gz 6c5ce5aabbb8d6e1e2e2930397d34cf173417d6e
43dd223406a761ed9294a82082daec46ebe789466f22edc4bf3ea3226f1c2825 xray-loong64.gz 695fe3ca2f1a1b32bc89ec1372fa8159393f9418
9695ee03ea780fadf2c54aed41e823fe68e2fe54de15ef9742d51adf9fc4799e xray-mips.gz 50136560c8c406e05445574a1556864cba124ebb
079339d7317a642fcde2109e79bc6900b5954e7529a777de1f44935f1bad417d xray-mips64.gz 36353074f27e133007a6a58497cc086d3c4d7d2a
087b3390f315c04a0711efe3d48f3579df994b84e9d863e2d0996ebb114ef4cf xray-mips64le.gz 97bff71aa4374cc2b4ce4b91cc59302ce90a4ade
2605d1790536a8457f99da08e2d4288e2ac8a53920d26399f3828c3a29fbc260 xray-mipsle.gz d356fc03222386212d8eb78fc7398bab0db284a8
d4d5647a4bd5406b34cf4fbe420ea7665b7f34073f987e83c021aa2f611abf97 xray-riscv64.gz 596d9e0f993118b27a28971a39a6978152e25b4d
'
# a folder or an address with the files (the phone / PC program, the lab): nothing else is asked then
BASE="$XLITE_BASE"
SHARE=/usr/share/xlite
# The whole install is one function, called on the last line: a download of this script cut half way (wget | sh)
# runs nothing at all. Every file is checked (sha256, not optional), unpacked aside, checked again, the installed
# files saved, then each new file copied next to its place and renamed over it; any failure on the way puts the
# saved files and settings back (rollback), and the release file (what the page and updates read) is written last

say() { echo "[XLite] $*"; }
die() { echo "[XLite] خطأ: $*"; exit 1; }
# the lab's fault points (XLITE_FAIL_AT=name): never set on a router
failpoint() { [ "${XLITE_FAIL_AT:-}" != "$1" ]; }

# One file, from whichever place answers: GitHub is often cut off (its address times out) while the others work. Each
# try is short, a cut download goes on from where it stopped, also from another place, and only the file with the sha256
# written in FILES is taken, wherever it came from
places() {   # name commit
	local g="https://github.com/$REPO/releases/download/$TAG/$1" h
	if [ -n "$2" ]; then
		for h in cdn.jsdelivr.net fastly.jsdelivr.net; do echo "https://$h/gh/$REPO@$2/$1"; done
		echo "https://raw.githubusercontent.com/$REPO/$2/$1"
	fi
	echo "$g"
	[ -n "$2" ] && for h in gcore.jsdelivr.net testingcf.jsdelivr.net; do echo "https://$h/gh/$REPO@$2/$1"; done
	for h in ghfast.top gh-proxy.com ghproxy.net; do echo "https://$h/$g"; done
}
sum_of() { echo "$FILES" | awk -v f="$1" '$2 == f {print $1}'; }
size() { if [ -f "$1" ]; then wc -c < "$1"; else echo 0; fi; }
dl() {   # url file connect-seconds (more curl options)
	local u="$1" f="$2" c="$3" n=0 rc was; shift 3
	command -v curl > /dev/null 2>&1 || { wget -q -T "$c" -O "$f" "$u" 2>/dev/null; return; }
	while [ $n -lt 4 ]; do
		n=$((n + 1)); was=$(size "$f")
		curl -fsSL -C - --connect-timeout "$c" --speed-limit 1500 --speed-time 15 -m 600 "$@" -o "$f" "$u" 2>/dev/null; rc=$?
		[ $rc = 0 ] && return 0
		[ $rc = 33 ] && { rm -f "$f"; continue; }   # this one cannot go on from the middle
		[ "$(size "$f")" -gt "$was" ] || return 1
	done
	return 1
}
get() {   # name file
	local want c u r h
	want=$(sum_of "$1"); c=$(echo "$FILES" | awk -v f="$1" '$2 == f {print $3}')
	[ -n "$want" ] || return 1
	good() { [ -s "$1" ] && [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$2" ]; }
	case "$BASE" in
	/*) mv "$BASE/$1" "$2" 2>/dev/null && good "$2" "$want"; return ;;
	?*) dl "$BASE/$1" "$2" 20 && good "$2" "$want"; return ;;
	esac
	rm -f "$2"
	for r in 8 25 core; do
		# the last round: through XLite's own connection, when it is up (an update)
		[ $r = core ] && { command -v curl > /dev/null 2>&1 && [ -x /usr/bin/xlite ] && pidof xray > /dev/null 2>&1 || break; }
		for u in $(places "$1" "$c" | awk -v g="https://$WELL/" 'index($0, g) == 1 {print; next} {l = l $0 "\n"} END {printf "%s", l}'); do
			h=${u#https://}; h=${h%%/*}
			if [ $r = core ]; then dl "$u" "$2" 15 --socks5-hostname 127.0.0.1:20177; else dl "$u" "$2" $r; fi && {
				good "$2" "$want" && { WELL=$h; return 0; }   # (asked first for the next file)
				rm -f "$2"
			}
			say "  $h ما نفع، أجرّب غيره"
		done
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

# this CPU's core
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

# the packages: from OpenWrt's own server, or one of its mirrors when that one does not answer (the lists are signed
# by OpenWrt: a mirror cannot change a package). The router's own list of servers is not touched: a copy is put over it
# for the moment of the install
if [ $PM = opkg ]; then FEEDS=/etc/opkg/distfeeds.conf; else FEEDS=/etc/apk/repositories.d/distfeeds.list; fi
unbind() { [ -n "$BOUND" ] && { umount "$FEEDS" 2>/dev/null || umount -l "$FEEDS" 2>/dev/null; }; BOUND=; }
trap 'unbind; rm -rf "$TMP"' EXIT
trap 'exit 1' INT TERM HUP
OFF='https\{0,1\}://downloads\.openwrt\.org'
feed_up() {   # $1 = what stands for downloads.openwrt.org
	local u
	u=$(grep -v '^ *#' $FEEDS 2>/dev/null | grep -o "$OFF[^ ]*" | head -n 1 | sed "s#$OFF#$1#")
	[ -n "$u" ] || return 1
	case "$u" in *.adb) ;; *) u=$u/Packages.sig ;; esac
	rm -f $TMP/feed; dl "$u" $TMP/feed 8; [ -s $TMP/feed ]
}
updated=0
pkg_lists() {
	local m
	[ $updated = 0 ] || return 0
	updated=1
	say "تحديث قوائم الحزم..."
	for m in $XLITE_FEED https://downloads.openwrt.org https://mirrors.tuna.tsinghua.edu.cn/openwrt https://mirrors.ustc.edu.cn/openwrt https://mirrors.aliyun.com/openwrt; do
		feed_up "$m" || { say "  ${m#http*://} ما يرد، أجرّب غيره"; continue; }
		if [ "$m" != https://downloads.openwrt.org ]; then
			sed "s#$OFF#$m#" $FEEDS > $TMP/feeds && mount -o bind $TMP/feeds $FEEDS 2>/dev/null && BOUND=1 || continue
		fi
		$PM update > "$TMP/pm.log" 2>&1
		return 0
	done
	# a maker's own servers, or none that answers: as the router is set
	grep -qs "$OFF" $FEEDS || $PM update > "$TMP/pm.log" 2>&1
}
pkg_install() {
	pkg_lists
	if [ $PM = opkg ]; then opkg install "$@" >> "$TMP/pm.log" 2>&1; else apk add "$@" >> "$TMP/pm.log" 2>&1; fi
}
# the packages that came along from the phone / PC (checked there against OpenWrt's signature)
[ $PM = opkg ] && [ -n "$XLITE_PKGS" ] && ls "$XLITE_PKGS"/*.ipk > /dev/null 2>&1 && { say "تنصيب المتطلبات من الجهاز..."; opkg install "$XLITE_PKGS"/*.ipk > "$TMP/pm.log" 2>&1; }

# what XLite needs (most of it is already there with LuCI and fw4)
need=""
for p in ucode-mod-fs ucode-mod-uci rpcd-mod-ucode kmod-nft-tproxy curl ca-bundle; do
	have_pkg "$p" || need="$need $p"
done
ip -V 2>&1 | grep -q iproute2 || need="$need ip-full"
missing=""
# asked by the phone / PC program before it downloads: what this router needs
if [ -n "$XLITE_PROBE" ]; then
	c=$CORE; grep -aq 'VLESS downlink splice' /usr/bin/xray 2>/dev/null && c=
	[ -n "$c" ] && [ "$(cat $SHARE/bin/core.sum 2>/dev/null)" = "$(sum_of "xray-$c.gz")" ] && { [ -x $SHARE/bin/xray ] || [ -s $SHARE/bin/xray.gz ]; } && c=
	echo "XL pm $PM"; echo "XL core $c"; echo "XL need$need"; . /etc/openwrt_release; echo "XL os $DISTRIB_RELEASE $DISTRIB_ARCH"
	[ $PM = opkg ] && [ -n "$need" ] && { sed -n 's/^src\/gz /XL feed /p' $FEEDS /etc/opkg/customfeeds.conf 2>/dev/null
		for f in /etc/opkg/keys/*; do sed -n 's/^\(RW.*\)/XL key \1/p' "$f"; done 2>/dev/null
		opkg list-installed 2>/dev/null | awk '{print "XL has " $1}'; }
	exit 0
fi
if [ -n "$need" ]; then
	say "تنصيب المتطلبات:$need"
	for p in $need; do
		have_pkg "$p" && continue
		pkg_install "$p"; have_pkg "$p" || command -v "$p" > /dev/null 2>&1 || missing="$missing $p"
	done
fi
for p in ucode-mod-fs ucode-mod-uci rpcd-mod-ucode; do
	case " $missing " in *" $p "*) die "ما انصب $p: الراوتر ما وصل لمستودع الحزم ولا لبدائله. استعمل طريقة التلفون أو الكمبيوتر";; esac
done
case " $missing " in *" curl "*) say "تنبيه: curl ما انصب (مستودع الحزم ما يرد). الأداة تحتاجه: من يرجع النت أعد كود التثبيت";; esac
# optional: the DNS guard asks the core's DNS itself with it (OpenWrt 24.10 and later). Not in 22.03 / 23.05: nslookup,
# trusted only once it got an answer from the working core
have_pkg ucode-mod-socket || { [ -z "$missing" ] && pkg_install ucode-mod-socket; } || say "(ucode-mod-socket مو موجود بهالإصدار: فحص DNS النواة يكون بـ nslookup)"
TPROXY=1
case " $missing " in *" kmod-nft-tproxy "*)
	TPROXY=0
	say "تنبيه: kmod-nft-tproxy ما انصب، فالتحويل يكون redirect (TCP بس) لحد ما ينصب"
	command -v mx2000-kmods > /dev/null 2>&1 && say "على MX2000: شغّل mx2000-kmods ثم opkg install kmod-nft-tproxy";;
esac

# the tool
say "تنزيل XLite $VERSION..."
get xlite.tar.gz "$TMP/xlite.tar.gz" || die "التنزيل فشل من كل المصادر. استعمل طريقة التلفون أو الكمبيوتر"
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
OLDV=$( [ -f $SHARE/release ] && . $SHARE/release 2>/dev/null; echo "$VERSION $BUILD" )   # (in a shell of its own: these are the new ones here)
[ -f $SHARE/release ] || OLDV=""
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
	want=$(sum_of "xray-$CORE.gz")
	if [ -n "$want" ] && [ "$have" = "$want" ] && { [ -x $SHARE/bin/xray ] || [ -s $SHARE/bin/xray.gz ]; }; then
		CORE_NOTE="النواة المخففة ($CORE) بدون تغيير"
	else
		say "تنزيل النواة المخففة ($CORE)..."
		get "xray-$CORE.gz" "$TMP/xray.gz" || die "تنزيل النواة فشل من كل المصادر. استعمل طريقة التلفون أو الكمبيوتر"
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

# the version that was here, kept for "xlite rollback" and the page's "back to the last version": an update to another
# version only, and when the flash has three times its room. (The core is not in it: it is the same one, or the new one)
if [ -n "$OLDV" ] && [ "$OLDV" != "$VERSION $BUILD" ] && [ -d $TMP/old ]; then
	rm -f $TMP/old$SHARE/bin/core.sum; mkdir -p /etc/xlite
	if (cd $TMP/old && tar -czf $TMP/prev.tgz .) 2>/dev/null && [ "$(df -k /etc 2>/dev/null | awk 'NR == 2 {print $4 + 0}')" -gt $(( $(wc -c < $TMP/prev.tgz) * 3 / 1024 )) ] &&
		cp $TMP/prev.tgz /etc/xlite/prev.tgz.new && mv -f /etc/xlite/prev.tgz.new /etc/xlite/prev.tgz; then echo "$OLDV" > /etc/xlite/prev.ver
	else rm -f /etc/xlite/prev.tgz.new; fi
fi

# the servers and subscriptions of older versions get sections of their own names (ids.uc), old values their new ones
ucode -L /usr/share/ucode $SHARE/gen.uc migrate > /dev/null 2>&1

# an old hand fix (v1.0) appended an export line to lib.uc; it breaks the new one: take it out, then
# check that the backend compiles before LuCI uses it
sed -i '/^export { parse_link, outbound, xray_config, nft_rules, nft_redirect };$/d' /usr/share/ucode/xlite/lib.uc
ucode -L /usr/share/ucode -e "loadfile('/usr/share/rpcd/ucode/xlite.uc');" > /tmp/xlite-check.log 2>&1 || echo "تحذير: $(head -n 3 /tmp/xlite-check.log)"
# a start of the version before this one, bonding on: its watch keeps the lock of the service for up to 2 minutes, and the update waited.
# another number in here ends that watch at once (the start further down begins its own)
[ -f /tmp/xlite/guard.id ] && echo 0 > /tmp/xlite/guard.id
/etc/init.d/xlite enable
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
# a reload, not a restart: rpcd takes the new backend and keeps who is logged in (a restart threw the person out of LuCI
# at every update). Only when the backend is not there after it (its ucode plugin was just installed): a restart
/etc/init.d/rpcd reload > /dev/null 2>&1
sleep 2
ubus list xlite > /dev/null 2>&1 || { /etc/init.d/rpcd restart > /dev/null 2>&1; sleep 1; }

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
	[ -x /etc/init.d/v2raya ] && say "v2rayA يبقى شغال. من تشغّل XLite تسألك قبل ما توقفه، ويرجع وحده من تطفيها."
fi
exit 0
}
main "$@"
