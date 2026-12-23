# Acceptance rules (the judge applies these to every part)

Compared with the owner's original core (`1-xray-mod.patch` only) and with the last accepted build.

## Must hold, or the part is returned
- No crash, panic or new race (verify.sh `unit`, `life`; races in `tools/known-races.txt` excepted).
- No leak: after `soak` the sockets are back to the start value, idle CPU is 0, memory at most 1.3 x the
  original's, peak sockets at most 1.5 x the original's.
- Data intact: every md5/integrity check passes (`bench/vm/stress.py` for anything on the download path).
- The owner's features all present (verify.sh `feat`) and zero copy still used where it was (tcp,
  http header, httpupgrade without TLS).
- No case of `life` that the original passes fails now.
- Throughput not lower by more than 2 % on tcp and httpupgrade; page loads not slower by more than 5 %.
- Every new behaviour has an off switch, and the off switch really turns it off (measure it once).

## Needed for a claimed gain
- A gain is claimed only from the average of at least 6 runs per variant, run in the same batch, with the
  spread reported. One batch of 5 has contradicted another before.
- A difference inside the spread of an A/A run (same binary twice) is "no difference", never a gain.
- The case the owner cares about first: VLESS + httpupgrade and VLESS TCP, without TLS; then with TLS.

## Return or drop
- Return with one concrete reason the engineer can act on; a part returned twice is dropped.
- When the numbers are mixed (better on one case, worse on another), do not decide: give both to the
  orchestrator, who asks the owner.
