#!/bin/bash
# Runs on the ubuntu-22.04 runner (sudo). Produces rootfs-base.tar (cached).
set -euxo pipefail
DIR=$PWD/rootfs-base
sudo rm -rf "$DIR"; mkdir -p "$DIR"
PKGS=iproute2,iptables,ethtool,iperf3,python3,openssl,curl,tcpdump,kmod,procps,busybox,ca-certificates
# bullseye left the main mirrors for archive.debian.org (no armel there any more):
# try the main mirror first, then the archive. Signatures checked with the Debian keyring.
sudo apt-get install -y -qq debian-archive-keyring >/dev/null
KR=/usr/share/keyrings/debian-archive-keyring.gpg
MIRROR=""
# G5_MIRRORS overrides the list (local runs behind an HTTPS-only proxy use https://).
for m in ${G5_MIRRORS:-http://deb.debian.org/debian http://archive.debian.org/debian}; do
  sudo rm -rf "$DIR"; mkdir -p "$DIR"
  if sudo debootstrap --arch=armel --foreign --variant=minbase --keyring=$KR --include=$PKGS bullseye "$DIR" "$m"; then MIRROR=$m; break; fi
  echo "debootstrap failed with $m"
done
[ -n "$MIRROR" ] || { echo "FAIL: no mirror served bullseye armel"; exit 1; }
echo "mirror used: $MIRROR"
sudo cp /usr/bin/qemu-arm-static "$DIR/usr/bin/"
sudo chroot "$DIR" /debootstrap/debootstrap --second-stage
sudo chroot "$DIR" update-alternatives --set iptables /usr/sbin/iptables-legacy
sudo chroot "$DIR" update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy
sudo chroot "$DIR" iptables --version
# keep apt usable inside the image (tests do not need it, but avoid a dead mirror)
echo "deb $MIRROR bullseye main" | sudo tee "$DIR/etc/apt/sources.list" >/dev/null
sudo chroot "$DIR" sh -c 'apt-get clean; rm -rf /var/lib/apt/lists/*'
sudo rm -f "$DIR/usr/bin/qemu-arm-static"
sudo tar -C "$DIR" -cf rootfs-base.tar .
sudo rm -rf "$DIR"
