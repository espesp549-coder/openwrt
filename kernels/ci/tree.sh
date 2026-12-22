# tree.sh <url> <dest>: download a GPL archive, move its 3.18.31 ARM kernel tree to <dest>
set -u; U=$1; D=$2; W=$(mktemp -d "$PWD/w.XXXX")
curl -fsSL --retry 5 --retry-delay 10 --max-time 3000 -A "Mozilla/5.0" -o "$W/a" "$U" || { echo "DOWNLOAD FAILED $U"; rm -rf "$W"; exit 1; }
echo "archive $(stat -c %s "$W/a") bytes sha256 $(sha256sum "$W/a" | cut -d' ' -f1)"
mkdir "$W/x"; tar -xf "$W/a" -C "$W/x" 2>/dev/null || 7z x -y -o"$W/x" "$W/a" >/dev/null; rm -f "$W/a"
for r in 1 2 3; do find "$W/x" -type f \( -name '*.tar' -o -name '*.tgz' -o -name '*.tar.gz' -o -name '*.tar.bz2' -o -name '*.tar.xz' -o -name '*.zip' \) | grep -iE '(kernel|linux|opensource|mr1100|9x50)[^/]*$' | while read -r a; do
  mkdir -p "$a.d"; { tar -xf "$a" -C "$a.d" 2>/dev/null || 7z x -y -o"$a.d" "$a" >/dev/null 2>&1; } && rm -f "$a"; done; done
find "$W/x" -maxdepth 3 | sed "s#$W/x/##" | head -40
K=$(find "$W/x" -name Makefile -size -80k -print0 | xargs -0 grep -l '^SUBLEVEL = 31' | while read -r m; do d=$(dirname "$m"); [ -d "$d/arch/arm" ] && echo "$d"; done | head -1)
[ -n "$K" ] || { echo "NO KERNEL TREE"; rm -rf "$W"; exit 1; }
echo "tree: ${K#$W/x/}"; mv "$K" "$D"; rm -rf "$W"
