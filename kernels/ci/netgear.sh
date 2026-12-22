set -u; O=$PWD/$1; mkdir -p "$O" fw; G=http://www.downloads.netgear.com/files/GDC; A="Mozilla/5.0"
{ for p in https://www.downloads.netgear.com/files/GDC/2649_GPLv1.html https://kb.netgear.com/2649/NETGEAR-Open-Source-Code-for-Programmers-GPL; do
  curl -sSL --max-time 120 -A "$A" -o p.html -w "%{http_code} %{size_download} $p\n" "$p"; tr '\n' ' ' < p.html | sed 's#</tr>#\n#gI' | grep -iE 'mr1100|9x50|nighthawk.?m1' | sed 's/<[^>]*href="\([^"]*\)"[^>]*>/ [\1] /g;s/<[^>]*>/ /g;s/  */ /g'; done; } > "$O/gpl-page.txt" 2>&1
cat "$O/gpl-page.txt"
{ i=0; for u in "$@"; do i=$((i+1)); f=fw/$i-$(basename "$u"); curl -fsSL --retry 3 --max-time 900 -A "$A" -o "$f" "$u" || { echo "DOWNLOAD FAILED $u"; continue; }; echo "$(sha256sum "$f")"; case "$f" in *.zip) 7z x -y -ofw/$i.d "$f" >/dev/null; rm "$f";; esac; done
find fw -name '*.spk' -print0 | xargs -0 python3 -I kernels/ci/probe.py; } > "$O/firmware.txt" 2>&1; cat "$O/firmware.txt"
{ for v in 12.06.08.00 12.04.02.00 12.06.21.00 12.06.39.00 12.05.05.12 12.05.05.14 12.02.06.00 12.02.06.01 10.20.05.02 12.06.03.00; do for n in \
  MR1100/MR1100NAS_V${v}_00.zip MR1100-100EUS/MR1100EUS_V${v}_00.zip MR1100/MR1100_V${v}.zip MR1100-1RDMES/MR1100RDMES_V${v}_00.zip MR1100-1EEEUS/MR1100EEEUS_V${v}_00.zip \
  MR1100/MR1100-100NAS_23113828_NTG9x50C_${v}_00_GenericNA_04.00.secc.spk MR1100/MR1100-100NAS_23113828_NTG9x50C_${v}_00_GenericNA_03.00.secc.spk MR1100/MR1100-100NAS_23113828_NTG9x50C_${v}_00_GenericNA_02.00.secc.spk; do
  c=$(curl -sIL -o /dev/null -w '%{http_code}' --max-time 30 -A "$A" "$G/$n"); echo "$c $G/$n"; done; done; } > "$O/more-firmware.txt"; grep -v '^404' "$O/more-firmware.txt"
