#!/bin/sh
# print every file in /sys/module/xlite_gro/parameters/ (does not fail if missing)
D=${1:-/sys/module/xlite_gro/parameters}
if [ ! -d "$D" ]; then echo "params: $D not present"; exit 0; fi
for f in "$D"/*; do [ -f "$f" ] && printf '%s=%s\n' "$(basename "$f")" "$(cat "$f" 2>&1)"; done
