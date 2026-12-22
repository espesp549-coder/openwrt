f=0; for s in $(seq $1 $2); do ./h10 1 30000 $s >o_$1.txt 2>&1 || { f=1; echo "seed $s"; tail -3 o_$1.txt; }; done; echo "seeds $1-$2 done, failed=$f"
