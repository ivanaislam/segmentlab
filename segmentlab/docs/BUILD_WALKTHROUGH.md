# Build Walkthrough: How the Lab Was Built

This is the story of how SegmentLab was built, day by day, with the evidence (screenshots) from the real lab. Follow it to rebuild the same network. The reasoning behind every step is given as **Why**.

> Environment: a Windows laptop with 16 GB RAM running Oracle VirtualBox. Everything stays inside private virtual networks.

## Day 2: Design on paper

**What:** Fix the topology, the IP plan and a first policy matrix before touching any VM.
**Why:** The network and the automated tests are built from the same security policy. If the policy is vague, the firewall rules and the tests will disagree later.

| Zone | VLAN | Subnet | Gateway (pfSense) | Host |
|---|---|---|---|---|
| Student | 10 | 10.10.10.0/24 | 10.10.10.1 | Seed Observer (10.10.10.10) |
| Server | 30 | 10.10.30.0/24 | 10.10.30.1 | Metasploitable2 (10.10.30.10) |
| Management | 99 | 10.10.99.0/24 | 10.10.99.1 | Kali (10.10.99.10) |
| DMZ | own interface | 172.16.50.0/24 | 172.16.50.1 | dmz-web (172.16.50.10) |
| WAN (simulated internet) | n/a | 192.168.100.0/24 | DHCP | pfSense WAN, Seed Target |
| VPN tunnel | n/a | 10.8.0.0/24 | n/a | remote admin |

The policy is **default deny**. Metasploitable2 was chosen as the internal server because it already runs SSH, FTP and MySQL, which gives real services to test allow and deny rules against. It is deliberately vulnerable, so it only ever sits behind the firewall.

## Day 3: Lab environment

**What:** Take snapshots of the existing VMs, create a VirtualBox **NAT Network** called `wan-sim` (192.168.100.0/24, DHCP on), and create two new VMs: pfSense and dmz-web.
**Why:** Snapshots are save points, so a broken firewall can be restored in about a minute. A NAT *Network* (not plain NAT) lets several VMs share one simulated internet and still reach the real internet through the laptop.

![pfSense VM settings: 1024 MB RAM, 2 CPUs, 16 GB disk, adapter 1 on wan-sim, adapter 2 on trunk, adapter 3 on dmz](images/pfsense-vm-settings.png)

*pfSense VM: 1024 MB RAM, 2 CPUs, 16 GB disk, adapter 1 on `wan-sim`, adapter 2 on `trunk`, adapter 3 on `dmz`.*

![curl localhost on dmz-web returns the Welcome to nginx page](images/dmz-web-nginx.png)

*dmz-web is a minimal Debian install with Nginx. `curl localhost` returns the "Welcome to nginx!" page, so the web service works.*

## Day 4: The VLAN switch

**What:** Build a small Debian VM called `switch` and turn it into a VLAN-aware switch with a Linux bridge. It has four adapters:

| VirtualBox adapter | Interface | Network | Role |
|---|---|---|---|
| 1 | enp0s3 | trunk | Trunk to pfSense, carries VLANs 10, 30 and 99 tagged |
| 2 | enp0s8 | vlan10 | Access port, Student |
| 3 | enp0s9 | vlan30 | Access port, Server |
| 4 | enp0s10 | vlan99 | Access port, Management |

**Why:** The project needs real IEEE 802.1Q tagging, not just separate VirtualBox networks that are called VLANs. VirtualBox has no VLAN switch, so a Linux bridge with VLAN filtering plays that part.

The script is in [`scripts/switch-up.sh`](../scripts/switch-up.sh). Key points:

- `vlan_filtering 1` makes the bridge VLAN-aware.
- `vlan_default_pvid 0` removes the default VLAN 1, so the trunk has no native VLAN and untagged frames on the trunk are dropped.
- `pvid untagged` on an access port adds the tag on the way in and removes it on the way out.

![ip link on the switch shows the four interfaces](images/switch-ip-link.png)

*`ip link` shows the four interfaces in adapter order.*

![bridge vlan show: the trunk carries VLANs 10, 30 and 99, each access port belongs to one VLAN](images/switch-bridge-vlan-show.png)

*`bridge vlan show`: the trunk (enp0s3) carries VLANs 10, 30 and 99; each access port belongs to one VLAN as `PVID Egress Untagged`.*

A bridge created by hand disappears on reboot, so the script is wrapped in a systemd service ([`scripts/segmentlab-switch.service`](../scripts/segmentlab-switch.service)).

![The systemd service file](images/switch-systemd-service.png)

![The same VLAN table after a reboot](images/switch-after-reboot.png)

*After a reboot the same VLAN table appears without running the script by hand: the switch configuration is persistent.*

## Day 5: Install pfSense and assign interfaces

**What:** Install pfSense 2.9.0 Community Edition from the Netgate Installer, then create VLAN interfaces 10, 30 and 99 on the trunk (`em1`) and assign interfaces:

| pfSense name | Interface | Zone | IPv4 address |
|---|---|---|---|
| WAN | em0 | wan-sim | 192.168.100.6/24 (DHCP) |
| LAN | em1.99 | Management | 10.10.99.1/24 |
| OPT1 | em2 | DMZ | 172.16.50.1/24 |
| OPT2 | em1.10 | Student | 10.10.10.1/24 |
| OPT3 | em1.30 | Server | 10.10.30.1/24 |

**Why:** pfSense is the firewall in the middle of the network. Its rules *are* the security policy that the tests check, and it also supplies the DMZ and the VPN.

![Interface assignment summary before confirming](images/pfsense-assign-interfaces.png)

![pfSense console menu with all five interfaces and their addresses](images/pfsense-console.png)

## Day 6: Management access to pfSense

**What:** Move Kali onto the Management VLAN, give it 10.10.99.10/24 with gateway 10.10.99.1, open the pfSense web interface from Kali, run the setup wizard, fix hardware offload, rename interfaces and back up the configuration.
**Why:** Kali is the management and test machine, so it must reach the firewall first. A successful ping from Kali to 10.10.99.1 proves the whole path works: Kali, the switch's VLAN 99 access port, the trunk and pfSense's `em1.99` interface (3 packets sent, 3 received, 0% loss).

![Kali adapter 1 attached to the internal network vlan99](images/kali-vlan99-adapter.png)

**Web page timed out although ping worked.** Hardware offloading on virtual network cards is a known cause. Disabling checksum, TCP segmentation and large receive offload (System, Advanced, Networking) fixed it permanently.

![The three Disable hardware offload options ticked](images/pfsense-offload-settings.png)

**Readable interface names.** LAN, OPT1, OPT2 and OPT3 were renamed MGMT, DMZ, STUDENT and SERVER, so rules and reports are easier to read.

![The Interfaces menu lists WAN, MGMT, DMZ, STUDENT and SERVER](images/pfsense-interface-names.png)

> The wizard also sets the admin password. It is deliberately not written anywhere in this repository.

## Day 7: Connect the other VMs

**What:** Attach each VM to its own network, give it an address and check it from Kali.

| VM | Zone | Network | Address | How it was set |
|---|---|---|---|---|
| Seed Observer | Student | vlan10 | 10.10.10.10/24 | nmcli (NetworkManager) |
| Metasploitable2 | Server | vlan30 | 10.10.30.10/24 | /etc/network/interfaces |
| dmz-web | DMZ | dmz | 172.16.50.10/24 | /etc/network/interfaces |
| Seed Target | Outside (WAN) | wan-sim | 192.168.100.7/24 | DHCP |

**Why:** The network only means something once every zone contains a real machine. Pinging each machine from Kali proves the full path for that zone. Replies from pfSense's own interfaces came back with TTL 64, while replies from the VMs behind it came back with TTL 63. The drop of one shows that the packet really crossed pfSense and was routed between VLANs.

![Ping from Kali to the Student interface and to Seed Observer](images/ping-student-zone.png)

![Seed Observer static address](images/seed-observer-address.png)

![Metasploitable2 address](images/metasploitable-address.png)

![Ping from Kali to the Server interface and Metasploitable2](images/ping-server-zone.png)

![dmz-web static address](images/dmz-web-address.png)

![Ping from Kali to the DMZ interface and dmz-web](images/ping-dmz-zone.png)

At this stage a VM could not ping its own gateway. That is expected: pfSense drops everything arriving on the Student, Server and DMZ interfaces until a rule allows it. This is default deny working.

![Seed Target on the WAN with 192.168.100.7 and a successful ping to 8.8.8.8](images/seed-target-wan.png)

## Day 8: Firewall rules

**What:** Write the pfSense rules for every interface from the policy matrix, then test each zone by hand from a machine inside it.
**Why:** pfSense checks the rules on the interface where a packet arrives, top to bottom, and **the first match wins**. Anything that matches no rule is dropped. Return traffic needs no rule, because pfSense tracks connections. A dropped packet shows up as a silent timeout, which the Scapy tests later classify as *filtered*.

**Aliases** keep the rules readable:

| Alias | Type | Value |
|---|---|---|
| DMZ_WEB | Host | 172.16.50.10 |
| SERVER_DB | Host | 10.10.30.10 |
| OUTSIDE_HOST | Host | 192.168.100.7 |
| PRIVATE_NETS | Network | 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16 |
| WEB_PORTS | Ports | 80, 443 |
| ADMIN_PORTS | Ports | 22, 443 |

![pfSense IP aliases](images/pfsense-aliases.png)

**The final rule set**, in the order pfSense reads it:

| Interface | # | Action | Traffic | Purpose |
|---|---|---|---|---|
| STUDENT | 1 | Pass | TCP, Student to DMZ_WEB, ports 80 and 443 | Reach the DMZ web server |
| STUDENT | 2 | Pass | TCP, Student to OUTSIDE_HOST, ports 80 and 443 | Reach the outside test host |
| STUDENT | 3 | Pass | TCP, Student to anything except PRIVATE_NETS, ports 80 and 443 | Reach the internet |
| STUDENT | 4 | Pass | TCP/UDP, Student to the firewall itself, port 53 | DNS |
| STUDENT | 5 | Block, logged | Any to any | Default deny |
| DMZ | 1 | Pass | TCP, DMZ_WEB to SERVER_DB, port 3306 | Web server reaches the database |
| DMZ | 2 | Block, logged | Any to any | Default deny |
| SERVER | 1 | Block, logged | Any to any | The Server zone starts no connections |
| MGMT | 1 | Pass | TCP, Management to any, ports 22 and 443 | Administration |
| MGMT | 2 | Pass | ICMP echo request, Management to any | Ping for testing |
| MGMT | 3 | Block, logged | Any to any | Default deny |
| WAN | 1 | Pass | TCP to DMZ_WEB, port 80 (created by the port forward) | Outside reaches the web server |
| WAN | 2 | Block, logged | Any to any | Default deny |
| OpenVPN | 1 | Pass | TCP, 10.8.0.0/24 to 10.10.99.0/24, ports 22 and 443 | VPN user administers Management |
| OpenVPN | 2 | Pass | ICMP, 10.8.0.0/24 to 10.10.99.0/24 | Ping for testing |
| OpenVPN | 3 | Block, logged | Any to any | Default deny |

On the MGMT interface the two default allow-everything rules were disabled, and the anti-lockout rule was kept so the pfSense web page stays reachable from Kali. On the WAN, the option *Block private networks* was switched off because the simulated internet uses private addresses.

### Student zone

![STUDENT rules: allow rules first, then default deny](images/pfsense-student-rules.png)

![nc from Seed Observer: port 80 succeeds, three port 22 tests time out](images/manual-test-student.png)

### DMZ and Server zones

From dmz-web, the database port 3306 on Metasploitable2 opened, while port 22 to the Server, Student and Management addresses was blocked.

![DMZ rules](images/pfsense-dmz-rules.png)

![SERVER rule: a single logged block](images/pfsense-server-rule.png)

![Tests on dmz-web using bash /dev/tcp](images/manual-test-dmz.png)

### Management zone

From Kali, ping and SSH succeeded on Metasploitable2 and dmz-web, while MySQL port 3306 timed out.

![MGMT rules](images/pfsense-mgmt-rules.png)

![Management tests](images/manual-test-management.png)

### WAN and the DMZ port forward

From Seed Target, `curl` to the pfSense WAN address (192.168.100.6) returned `200 OK` from Nginx, answered by dmz-web through the port forward. Port 22 to the internal addresses timed out.

![NAT port forward: WAN address port 80 to DMZ_WEB port 80](images/pfsense-nat-port-forward.png)

![WAN rules](images/pfsense-wan-rules.png)

![From Seed Target: the web page is reachable, port 22 times out](images/manual-test-outside.png)

![pfSense firewall log showing dropped packets recorded by the default deny rule](images/pfsense-firewall-log.png)

*The firewall log records drops by the default deny rule (these entries are from before the STUDENT rule order was corrected).*

## Day 9: Remote-access VPN

**What:** Build an OpenVPN remote-access VPN on pfSense and connect to it from Seed Target, which plays an outside user.
**Why:** The policy lets an administrator work from outside, but only on the Management zone and only over SSH and HTTPS (tests T18 to T20). Pushing a route for 10.10.99.0/24 only, and writing explicit rules on the OpenVPN interface, means the tunnel cannot reach the Student or Server zones.

Steps:

1. Create the server with the OpenVPN wizard (Local User Access): UDP 1194 on the WAN, tunnel network 10.8.0.0/24, Local Network 10.10.99.0/24, redirect gateway off, TLS authentication on, SHA256 and 2048-bit Diffie-Hellman. The wizard's allow-everything rule for the tunnel was **not** created; the tunnel rules are written by hand.
2. Create the user `vpnuser` and its certificate, install the `openvpn-client-export` package and export the client file with the **Legacy Client** option (Seed Target runs OpenVPN 2.4.12).
3. Write three rules on the OpenVPN interface: VPN to Management on 22 and 443, ICMP for testing, and a logged default deny.
4. Install `openvpn` and `openssh-server` on Seed Target and copy the client file across.

![OpenVPN server on pfSense](images/openvpn-server.png)

![WAN rules after the wizard: the UDP 1194 pass rule sits above default deny](images/pfsense-wan-rules-vpn.png)

### The clock and certificate problem

Connecting took several attempts. All failures came from certificates and from the time on the pfSense VM, not from the firewall rules.

| What was seen | Cause | Fix |
|---|---|---|
| Client Export: "Could not locate the CA reference for the server certificate" | The server certificate was not tied to a certificate authority pfSense could find | Created a new certificate authority and new certificates |
| Client log: unsupported certificate purpose | The server presented a user certificate | Created a certificate of type *Server Certificate* and selected it in the OpenVPN server settings |
| Client log: "Your certificate is not yet valid!" | The pfSense clock was 6 hours ahead (VirtualBox gave the laptop's local time, UTC+6, and pfSense read it as UTC) | Set the correct UTC time and made the certificates again |
| Client: "Unrecognized option ... data-ciphers" | The exported file was for OpenVPN 2.5 or newer, but the client has 2.4.12 | Exported again with *Legacy Client* ticked |

The lasting fix for the clock is the VirtualBox option **Hardware Clock in UTC Time** in the pfSense VM settings, together with the display time zone Asia/Dhaka.

### Result

The client connected and received the tunnel address 10.8.0.2. Tests run on Seed Target while the VPN was connected:

| Test | Result | Meaning |
|---|---|---|
| `ip a show tun0` | 10.8.0.2/24 | The tunnel is up |
| `ip route` | 10.10.99.0/24 via 10.8.0.1 | Only the Management network is routed into the tunnel |
| Ping 10.10.99.1 and 10.10.99.10 | 0% packet loss | ICMP to Management is allowed |
| SSH port on Kali (10.10.99.10:22) | succeeded | T18: VPN user reaches Management |
| Port 22 on Metasploitable2 (10.10.30.10) | timed out | T19: VPN to Server is blocked |
| Port 22 on Seed Observer (10.10.10.10) | timed out | T20: VPN to Student is blocked |

For the two blocked tests, temporary routes were added on Seed Target (`ip route add 10.10.30.0/24 dev tun0` and the same for 10.10.10.0/24), so its packets entered the tunnel and could be judged by the firewall.

## Problems met and how they were fixed

| Problem | Cause | Fix |
|---|---|---|
| Could not name adapter 1 on pfSense | "NAT" chosen instead of "NAT Network" | Attached it to NAT Network `wan-sim` |
| Debian installer preselected the wrong interface | Default (enp0s10) is on vlan99, which has no DHCP | Chose enp0s3, the adapter on `wan-sim` |
| Bridge script failed: "Device does not exist" | Typing mistakes (`vlan _filterring`, `vlan-default_pvid`, `enp0s7` instead of `enp0s8`) | Corrected the three mistakes |
| nano refused to save the service file | The path was missing the leading `/` | Reopened as `/etc/systemd/system/...` |
| `reboot` failed in the installer shell | The installer shell cannot restart the machine | Reset the VM from VirtualBox and removed the installer disc |
| First interface assignment was wrong | An arrow key was typed into the prompt and WAN was set to em1 | Cancelled and repeated without arrow keys |
| WAN received the DMZ address 172.16.50.1 | Wrong interface number while setting IP addresses | Set WAN back to DHCP, then set the others |
| pfSense web page timed out although ping worked | Hardware offload on virtual NICs | Disabled checksum, TSO and LRO offload |
| All Student tests timed out, including the allowed one | Default deny rule above the allow rules | Moved the block rule to the bottom |
| Port 80 test still timed out after the reorder | dmz-web was powered off, which looks like a firewall drop | Started dmz-web; now check a target is up before reading a timeout |
| Student DNS rule did not work | Protocol was TCP only; DNS mostly uses UDP | Changed to TCP/UDP |
| A Student rule was created on the WAN interface | The Interface field showed WAN | Set it to STUDENT before saving |
| Firefox: "Unable to connect" for the pfSense page | The switch VM was not running | Start order: switch, pfSense, then the others |
| `scp`: "No such file or directory" | Command run on Seed Target, file was on Kali | Ran `scp` on Kali to copy to Seed Target |

## Snapshots and backups

- `before-segmentlab` snapshots on Kali, Seed Observer and Metasploitable2.
- `day3-created` on pfSense and dmz-web, `day4-created` and `day4-bridge` on the switch VM, `day6-gui` on pfSense, `day7-addressed` on dmz-web.
- pfSense configuration XML backups from Diagnostics, Backup and Restore. **These files contain sensitive settings. Never commit them to a public repository.**
