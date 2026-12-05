#!/bin/sh
# HTTP :8080, HTTPS :8443, iperf3 :5201, all in ns srv, serving /srv/g5
cd /srv/g5
ip netns exec srv python3 -m http.server 8080 --bind 10.0.0.1 >/tmp/http.log 2>&1 &
ip netns exec srv openssl s_server -WWW -accept 8443 -cert cert.pem -key key.pem -quiet >/tmp/https.log 2>&1 &
ip netns exec srv iperf3 -s -D --logfile /tmp/iperf3s.log
for i in $(seq 1 60); do
  curl -s -o /dev/null http://10.0.0.1:8080/SHA256SUMS && break; sleep 1; done
echo "servers up after ${i}s"
