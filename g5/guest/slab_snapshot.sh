#!/bin/sh
# active objects of skbuff_head_cache and kmalloc-* ("name active_objs")
if [ -r /proc/slabinfo ]; then
  awk '$1=="skbuff_head_cache" || $1 ~ /^kmalloc-/ {print $1, $2}' /proc/slabinfo
else
  for d in /sys/kernel/slab/skbuff_head_cache /sys/kernel/slab/kmalloc-*; do
    [ -r "$d/objects" ] && echo "$(basename "$d") $(cut -d' ' -f1 "$d/objects")"
  done
fi
