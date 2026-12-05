#!/bin/sh
# Brief 5.4 topology. Idempotent enough for a single boot.
set -x
ip netns add srv; ip netns add lan
ip netns exec srv ip link set lo up; ip netns exec lan ip link set lo up
ip link add rmnet_data0 type veth peer name veth-srv
ip link set veth-srv netns srv
ip addr add 10.0.0.2/24 dev rmnet_data0; ip link set rmnet_data0 up
ip netns exec srv ip addr add 10.0.0.1/24 dev veth-srv
ip netns exec srv ip link set veth-srv up
ip link add veth-rtr type veth peer name veth-lan
ip link set veth-lan netns lan
ip addr add 10.1.0.1/24 dev veth-rtr; ip link set veth-rtr up
ip netns exec lan ip addr add 10.1.0.2/24 dev veth-lan
ip netns exec lan ip link set veth-lan up
ip netns exec lan ip route add default via 10.1.0.1
# device-like packets: MSS-sized, non-GSO; CHECKSUM_NONE on receive
ip netns exec srv ethtool -K veth-srv tso off gso off sg off tx off
ethtool -K rmnet_data0 rx off gro off
ethtool -K veth-rtr tso off gso off sg off
sysctl -w net.ipv4.ip_forward=1
iptables -t nat -A POSTROUTING -o rmnet_data0 -j MASQUERADE
iptables -t mangle -A POSTROUTING -o veth-rtr -j TTL --ttl-set 65
set +x
