#!/bin/bash
# usage: check_config.sh <fragment> <.config>  -> table; exit 1 if any line does not hold
frag=$1; cfg=$2; bad=0
while IFS= read -r l; do
  if [[ $l =~ ^CONFIG_([A-Za-z0-9_]+)=(.*)$ ]]; then
    k=CONFIG_${BASH_REMATCH[1]}; want=${BASH_REMATCH[2]}
    got=$(grep -E "^$k=" "$cfg" | cut -d= -f2-); [ -n "$got" ] || got="(unset)"
  elif [[ $l =~ ^#\ (CONFIG_[A-Za-z0-9_]+)\ is\ not\ set$ ]]; then
    k=${BASH_REMATCH[1]}; want="n"
    got=$(grep -E "^$k=" "$cfg" | cut -d= -f2-); [ -n "$got" ] || got="n"
  else continue; fi
  if [ "$got" = "$want" ]; then r=OK; else r=MISMATCH; bad=1; fi
  printf '%-40s want=%-4s got=%-8s %s\n' "$k" "$want" "$got" "$r"
done < "$frag"
[ $bad = 0 ] && echo "CONFIG CHECK: PASS" || echo "CONFIG CHECK: FAIL"
exit $bad
