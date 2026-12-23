#!/bin/bash
# Runner: rootfs-base.tar + guest scripts + hello.ko + test data -> out/rootfs.ext4
set -euxo pipefail
R=$PWD/rootfs-stage; sudo rm -rf "$R"; mkdir -p "$R"
sudo tar -C "$R" -xf rootfs-base.tar
sudo mkdir -p "$R/opt/g5/results" "$R/opt/g5/mod" "$R/srv/g5"
sudo cp g5/guest/*.sh g5/guest/*.py "$R/opt/g5/"; sudo chmod 755 "$R"/opt/g5/*.sh "$R"/opt/g5/*.py
sudo cp out/hello/hello.ko "$R/opt/g5/mod/"
# phase 2: xlite_gro builds for the test kernel (good one + test 10a variants), if built
if [ -f out/xlite/good/xlite_gro.ko ]; then
  sudo cp out/xlite/good/xlite_gro.ko "$R/opt/g5/mod/"
  for v in corrupt_ip_rcv corrupt_napi_gro_receive wrong_config wrong_release other_version; do
    sudo mkdir -p "$R/opt/g5/mod/$v"; sudo cp "out/xlite/$v/xlite_gro.ko" "$R/opt/g5/mod/$v/"; done
fi
# r8, for groups named r8...
[ -f out/xlite/r8/good/xlite_gro.ko ] && sudo mkdir -p "$R/opt/g5/mod/r8" && sudo cp out/xlite/r8/good/xlite_gro.ko "$R/opt/g5/mod/r8/"
# test-only stand-in for the modem driver, if built
[ -f out/fake/fake_rmnet.ko ] && sudo cp out/fake/fake_rmnet.ko "$R/opt/g5/mod/"
# test data, made on the runner (TCG would take ages): 1 GB, 500 MB, 20 MB random
sudo dd if=/dev/urandom of="$R/srv/g5/big1g.bin"   bs=1M count="${G5_BIG1_MB:-1024}" status=none
sudo dd if=/dev/urandom of="$R/srv/g5/big500m.bin" bs=1M count="${G5_BIG5_MB:-500}"  status=none
sudo dd if=/dev/urandom of="$R/srv/g5/f20m.bin"    bs=1M count=20   status=none
(cd "$R/srv/g5" && sudo sha256sum big1g.bin big500m.bin f20m.bin | sudo tee SHA256SUMS)
sudo openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj /CN=10.0.0.1 \
  -keyout "$R/srv/g5/key.pem" -out "$R/srv/g5/cert.pem" 2>/dev/null
cp "$R/srv/g5/SHA256SUMS" out/
sudo mkfs.ext4 -q -F -L g5root -d "$R" out/rootfs.ext4 "${G5_IMG:-3G}"
sudo chown "$(id -u)" out/rootfs.ext4
sudo rm -rf "$R"
