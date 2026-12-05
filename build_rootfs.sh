#!/bin/bash
# Runs on the ubuntu-22.04 runner (sudo). Produces rootfs-base.tar (cached).
set -euxo pipefail
DIR=$PWD/rootfs-base
sudo rm -rf "$DIR"; mkdir -p "$DIR"
PKGS=iproute2,iptables,ethtool,iperf3,python3,openssl,curl,tcpdump,kmod,procps,busybox,ca-certificates
sudo debootstrap --arch=armel --foreign --variant=minbase --include=$PKGS bullseye "$DIR" http://deb.debian.org/debian
sudo cp /usr/bin/qemu-arm-static "$DIR/usr/bin/"
sudo chroot "$DIR" /debootstrap/debootstrap --second-stage
sudo chroot "$DIR" update-alternatives --set iptables /usr/sbin/iptables-legacy
sudo chroot "$DIR" update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy
sudo chroot "$DIR" iptables --version
sudo chroot "$DIR" sh -c 'apt-get clean; rm -rf /var/lib/apt/lists/*'
sudo rm -f "$DIR/usr/bin/qemu-arm-static"
sudo tar -C "$DIR" -cf rootfs-base.tar .
sudo rm -rf "$DIR"
