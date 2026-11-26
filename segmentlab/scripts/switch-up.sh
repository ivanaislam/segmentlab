#!/bin/bash
# SegmentLab VLAN switch: a Linux bridge with VLAN filtering (802.1Q).
# Install on the Debian "switch" VM as /usr/local/sbin/switch-up.sh and make it executable.
#
#   enp0s3   trunk to pfSense      VLANs 10, 30, 99 (tagged)
#   enp0s8   Student access port   VLAN 10 (untagged)
#   enp0s9   Server access port    VLAN 30 (untagged)
#   enp0s10  Management access port VLAN 99 (untagged)
#
# vlan_default_pvid 0 removes the default VLAN 1, so the trunk has no native VLAN
# and untagged frames arriving on the trunk are dropped.

ip link add br0 type bridge vlan_filtering 1 vlan_default_pvid 0

for i in enp0s3 enp0s8 enp0s9 enp0s10; do
  ip addr flush dev $i
  ip link set $i master br0
  ip link set $i up
done

ip link set br0 up

for v in 10 30 99; do bridge vlan add dev enp0s3 vid $v; done

bridge vlan add dev enp0s8  vid 10 pvid untagged
bridge vlan add dev enp0s9  vid 30 pvid untagged
bridge vlan add dev enp0s10 vid 99 pvid untagged
