# mkoverlay.sh <overlay dir> <work dir>: 32-bit versions of the hot crypto loops, laid over Go's own files
set -e
o=$1 w=$2 r=$(go env GOROOT)/src x=$(go list -m -f '{{.Dir}}' golang.org/x/crypto)
fiat=$r/crypto/internal/fips140/nistec/fiat ecdh=$r/crypto/ecdh poly=$x/internal/poly1305
mkdir -p "$w"
cut_func() { awk -v f="^func $1\\\\(" '$0~f{s=1} !s{print} s&&/^}/{s=0}'; }
cut_func x25519ScalarMult < $ecdh/x25519.go | grep -v 'edwards25519/field"' > "$w/x25519.go"
cut_func p256Mul < $fiat/p256_fiat64.go | cut_func p256Square > "$w/p256_fiat64.go"
sed 's/(!amd64 \&\&/(!amd64 \&\& !arm \&\&/' $poly/mac_noasm.go > "$w/mac_noasm.go"
# sysmon wakes up every 20 us while anything runs, a thread switch each time. Its
# jobs (taking the P from a blocked system call, preemption after 10 ms) can do with 1 ms.
awk '/^func sysmon\(/{s=1} s&&/delay = 20$/{sub(/20/,"1000"); n++} s&&/^}/{s=0} {print} END{exit n!=2}' $r/runtime/proc.go > "$w/proc.go"
cat > "$w/overlay.json" <<J
{"Replace": {
"$r/runtime/proc.go": "$w/proc.go",
"$ecdh/x25519.go": "$w/x25519.go", "$ecdh/x25519_arm.go": "$o/x25519_arm.go",
"$fiat/p256_fiat64.go": "$w/p256_fiat64.go", "$fiat/p256_arm.go": "$o/p256_arm.go",
"$poly/mac_noasm.go": "$w/mac_noasm.go", "$poly/poly1305_arm.go": "$o/poly1305_arm.go"}}
J
