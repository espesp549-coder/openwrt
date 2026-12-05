# shared helpers; sourced
stage_begin() { echo "$1 $(date +%s)" > "/tmp/g5_stage_$1"; echo "::group::$1"; }
stage_end()   { local t0; t0=$(cut -d' ' -f2 "/tmp/g5_stage_$1"); echo "::endgroup::"; printf '%-22s %6ds\n' "$1" $(( $(date +%s) - t0 )) | tee -a "${TIMES:-out/times.txt}"; }
