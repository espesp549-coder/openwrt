#!/bin/bash
# jitter.sh <qemu.pid> <serial.log>: hang hunt only. After every "HROUND" line of the guest, stops QEMU six times for
# 0.5 s (the guest clock runs on), as a busy runner does. Makes a rare hang at the start of 50 downloads frequent.
n=0
while sleep 0.3; do
  m=$(grep -ac '^HROUND' "$2"); [ "$m" = "$n" ] && continue; n=$m
  p=$(cat "$1" 2>/dev/null) || continue
  for i in 1 2 3 4 5 6; do kill -STOP "$p" 2>/dev/null; sleep 0.5; kill -CONT "$p" 2>/dev/null; sleep 0.6; done
done
