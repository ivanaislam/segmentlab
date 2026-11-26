# SegmentLab Technical Manual

*Network Segmentation Validation Platform. Version for the final project, November 2026.*

> **Other documents:** [Beginner Guide](BEGINNER_GUIDE.md) (plain-language explanation) · [Build Walkthrough](BUILD_WALKTHROUGH.md) (day-by-day with screenshots) · [Test Cases](TEST_CASES.md) (all 35 tests) · [Threat Model](THREAT_MODEL.md)

## Contents

1. [Overview](#1-overview)
2. [Architecture](#2-architecture)
3. [Requirements and VM inventory](#3-requirements-and-vm-inventory)
4. [Building the lab network](#4-building-the-lab-network)
5. [Security policy and firewall rules](#5-security-policy-and-firewall-rules)
6. [Remote-access VPN](#6-remote-access-vpn)
7. [The validation engine](#7-the-validation-engine)
8. [Database](#8-database)
9. [Dashboard](#9-dashboard)
10. [Installation and usage](#10-installation-and-usage)
11. [Results](#11-results)
12. [Threat model](#12-threat-model)
13. [Troubleshooting](#13-troubleshooting)
14. [Security notes and known limitations](#14-security-notes-and-known-limitations)
15. [Future work](#15-future-work)

---

## 1. Overview

Writing firewall rules is not enough: an administrator needs evidence that the rules work from the point of view of each network zone. SegmentLab provides that evidence.

- **The lab** is a virtual enterprise network with six zones, separated by VLANs and one pfSense firewall.
- **The engine** reads 35 test cases from `policy.csv`, sends a probe from inside the source zone, classifies the answer as `open`, `closed` or `filtered`, and compares it with the expected `allow` or `deny`.
- **The database and dashboard** store every run in SQLite and show compliance, history, per-run reports and CSV export.

**Scope.** A private VirtualBox lab. It is not a production deployment, a compliance certification or an exhaustive security test.

## 2. Architecture

```mermaid
flowchart TB
    OUT["Outside (wan-sim)<br/>192.168.100.0/24<br/>Seed Target .7, VPN client"]
    DMZ["DMZ 172.16.50.0/24<br/>dmz-web (Nginx) .10"]
    PF{{"pfSense<br/>WAN em0, trunk em1, DMZ em2<br/>default deny, logged<br/>OpenVPN UDP 1194"}}
    SW["Debian VLAN switch<br/>802.1Q trunk: VLAN 10, 30, 99"]
    STU["Student VLAN 10<br/>10.10.10.0/24<br/>Seed Observer .10"]
    SRV["Server VLAN 30<br/>10.10.30.0/24<br/>Metasploitable2 .10"]
    MGT["Management VLAN 99<br/>10.10.99.0/24<br/>Kali .10"]

    OUT -- "WAN: HTTP 80 forward only" --> PF
    OUT -. "OpenVPN tunnel 10.8.0.0/24" .-> PF
    PF -- "em2" --> DMZ
    PF -- "tagged trunk (em1)" --- SW
    SW --- STU
    SW --- SRV
    SW --- MGT
```

### Zones and addressing

| Zone | VLAN | Subnet | pfSense gateway | Test host |
|---|---|---|---|---|
| Student | 10 | 10.10.10.0/24 | 10.10.10.1 | Seed Observer, 10.10.10.10 |
| Server | 30 | 10.10.30.0/24 | 10.10.30.1 | Metasploitable2, 10.10.30.10 |
| Management | 99 | 10.10.99.0/24 | 10.10.99.1 | Kali Linux, 10.10.99.10 |
| DMZ | none (own interface) | 172.16.50.0/24 | 172.16.50.1 | dmz-web, 172.16.50.10 |
| Outside (WAN) | none | 192.168.100.0/24 | DHCP | Seed Target, 192.168.100.7 |
| VPN tunnel | none | 10.8.0.0/24 | VPN endpoint | Remote client, 10.8.0.2 |

The design is **default deny**: traffic is blocked unless a rule explicitly allows it. All traffic between zones passes through pfSense, so each boundary is enforced in one place.

## 3. Requirements and VM inventory

**Host machine.** A computer with 16 GB RAM and Oracle VirtualBox. Virtual machines are kept lightweight (VirtualBox is used instead of GNS3 to save memory).

| VM | Role | Zone / network |
|---|---|---|
| Kali Linux | Management host, test controller, runs the engine and dashboard | Management, VLAN 99 |
| Seed Observer | Student client; runs Scapy probes for the Student zone | Student, VLAN 10 |
| Metasploitable2 | Internal server with SSH, FTP and MySQL to test against | Server, VLAN 30 |
| dmz-web (Debian, Nginx) | Public web server; runs bash probes for the DMZ zone | DMZ |
| Seed Target | Outside user and VPN client; runs Scapy probes for Outside and VPN | wan-sim (Outside) |
| pfSense | Firewall, router, DMZ gateway, OpenVPN server | WAN, trunk, DMZ |
| Debian switch | VLAN-aware Linux bridge | Trunk, VLAN 10, 30, 99 |

> Metasploitable2 is intentionally vulnerable. Never bridge it to a real or public network.

**Software on Kali:** Python 3, `scapy`, `flask`, `matplotlib` (see `requirements.txt`) and an `ssh` client. OpenVPN is not needed on Kali, because the VPN client runs on Seed Target (which needs `openvpn` installed).
**Software on Seed Observer and Seed Target:** Python 3 and Scapy (`sudo apt install python3-scapy`).

## 4. Building the lab network

### 4.1 VirtualBox networking

- **Outside** is simulated with a VirtualBox **NAT Network** called `wan-sim` (192.168.100.0/24), so inbound and outbound policy can be tested without exposing the lab to the real internet.
- The remaining links (trunk, DMZ) use private VirtualBox networks. The names are your choice; what matters is which VM is on which link:
  - pfSense WAN (`em0`) on `wan-sim`.
  - pfSense trunk (`em1`) on a private network shared only with the Debian switch's trunk adapter.
  - pfSense DMZ (`em2`) on a private network shared only with dmz-web.

### 4.2 VLAN switch (Debian)

VirtualBox has no VLAN switch, so a Debian VM acts as one with a **Linux bridge with VLAN filtering**.

| Adapter | Interface | Role | VLAN |
|---|---|---|---|
| 1 | `enp0s3` | Trunk to pfSense (tagged) | 10, 30, 99 |
| 2 | `enp0s8` | Student access port | 10 (untagged) |
| 3 | `enp0s9` | Server access port | 30 (untagged) |
| 4 | `enp0s10` | Management access port | 99 (untagged) |

Key settings:

- `vlan_filtering` is on, and `vlan_default_pvid` is **0**. This removes the implicit default VLAN, so untagged frames arriving on the trunk are dropped (no native VLAN).
- Membership is explicit per port.
- A systemd oneshot service, `segmentlab-switch.service`, runs the setup script at every boot, so the configuration survives a reboot.

The full script is [`scripts/switch-up.sh`](../scripts/switch-up.sh) (install it on the switch VM as `/usr/local/sbin/switch-up.sh`):

```bash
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
```

The boot-time service is [`scripts/segmentlab-switch.service`](../scripts/segmentlab-switch.service) (install as `/etc/systemd/system/segmentlab-switch.service`, then `sudo systemctl daemon-reload && sudo systemctl enable segmentlab-switch.service`). Verify with `bridge vlan show`: the trunk must list VLANs 10, 30 and 99, and each access port exactly one VLAN as `PVID Egress Untagged`.

![bridge vlan show output](images/switch-bridge-vlan-show.png)

### 4.3 pfSense

pfSense Community Edition provides five interfaces:

| Name | Interface | Address |
|---|---|---|
| WAN | `em0` | DHCP on 192.168.100.0/24 (192.168.100.6 in this lab) |
| MGMT | `em1.99` | 10.10.99.1/24 |
| STUDENT | `em1.10` | 10.10.10.1/24 |
| SERVER | `em1.30` | 10.10.30.1/24 |
| DMZ | `em2` | 172.16.50.1/24 |

Notes:

- The VLAN sub-interfaces (`em1.10`, `em1.30`, `em1.99`) are created on the trunk interface `em1`.
- Interfaces are renamed from generic `OPT` labels to zone names so rules and reports are easier to read.
- In the virtual environment, **hardware checksum offload, TCP segmentation offload and large receive offload were disabled** after the web interface timed out while ping still worked.
- The firewall is stateful, so return traffic for an allowed connection needs no separate rule.

**Aliases** keep rules readable: `DMZ_WEB`, `SERVER_DB`, `OUTSIDE_HOST`, `PRIVATE_NETS`, `WEB_PORTS`, `ADMIN_PORTS`.

![pfSense console showing WAN, MGMT, DMZ, STUDENT and SERVER interfaces up](images/pfsense-console.png)

*Figure: pfSense console with all five interfaces up.*

**Port forward.** WAN TCP 80 is forwarded to `DMZ_WEB`. Tests from Outside to the DMZ therefore target the pfSense WAN address (192.168.100.6), not the DMZ address.

## 5. Security policy and firewall rules

pfSense evaluates rules on the interface where traffic **enters**, top to bottom, and **the first match wins**. Each interface ends with a logged default-deny rule. Allow rules must come **before** the final block.

![pfSense STUDENT firewall rules: allow rules first, then the logged default deny](images/pfsense-student-rules.png)

*Figure: STUDENT interface rules. The allow rules come first and the logged default deny is last.*

| Source zone | Allowed | Blocked |
|---|---|---|
| Student | DNS (TCP and UDP 53) to the firewall; web (80/443) to the DMZ and internet | Server, Management |
| DMZ | `DMZ_WEB` to `SERVER_DB` on TCP 3306 only | Everything else |
| Server | None (starts no connections) | All traffic |
| Management | SSH/HTTPS (`ADMIN_PORTS`) to systems; ICMP for testing | Everything else |
| Outside | HTTP 80 to `DMZ_WEB` (port forward) | All internal networks |
| VPN | SSH/HTTPS and ICMP to Management | Student, Server |

**Why the DMZ may reach the database.** The web server needs data from the database, which lives in the protected Server zone. One narrow path (3306, from `DMZ_WEB` to `SERVER_DB` only) is the smallest opening that lets that work. It limits the damage if the web server is compromised, but it does not make the database immune: the database also needs its own protection (limited user privileges, strong credentials, input validation in the application).

## 6. Remote-access VPN

OpenVPN runs on pfSense.

| Setting | Value |
|---|---|
| Protocol and port | UDP 1194 |
| Tunnel network | 10.8.0.0/24 |
| Security | TLS authentication, SHA-256, 2048-bit Diffie-Hellman |
| Pushed route | Management subnet 10.10.99.0/24 only |
| Client | Seed Target, user `vpnuser`, interface `tun0` |
| Firewall rules | Allow SSH/HTTPS and ICMP to Management, then default deny |

Validation recorded during the build: `tun0` received 10.8.0.2/24; the route to 10.10.99.0/24 pointed through 10.8.0.1; ping to Management had 0% loss and SSH to Kali succeeded; SSH to the Server and Student hosts timed out as intended.

Notes: the client profile was exported in **Legacy** mode because OpenVPN 2.4.12 did not recognise the `data-ciphers` option. Certificate errors were fixed by creating certificates with the correct purpose and by correcting the VM clock (hardware clock in UTC, display zone Asia/Dhaka).

The `.ovpn` profile and the password file are **secrets**. Keep them out of the repository (the `.gitignore` already excludes them).

![pfSense OpenVPN server: UDP 1194, tunnel 10.8.0.0/24, remote access with TLS and user authentication](images/openvpn-server.png)

*Figure: OpenVPN server on pfSense.*

## 7. The validation engine

### 7.1 Files

| File | Role |
|---|---|
| `fullrun.py` | Entry point. Prepares each zone, runs all tests, prints totals, saves the run |
| `engine.py` | Runs every test of one source zone; chooses the probe method |
| `policy.csv` | The test cases |
| `policy.py` | `load_policy(path)`: reads and validates the CSV |
| `targets.py` | `TARGETS`, `is_up(ip)`, `dest_ip(source, dest)` |
| `probe.py` | `tcp_probe`, `udp_probe`, `run_probe` (Scapy) |
| `probe_batch.py` | Runs on remote VMs: JSON jobs in, JSON results out |
| `probe_nc.py` | `nc -z` over SSH for the Server zone |
| `runner.py` | `verdict(expected, result, service)` |
| `vpn_guard.py` | `check_vpn_tunnel`: stops the run if the tunnel is not really up |
| `db.py` | `save_run`, SQLite schema |
| `dashboard.py` | Flask dashboard |

### 7.2 `policy.csv`

```
ID,Source,Destination,Proto,Port,Expected,Group,Service
T01,Student,Outside,TCP,80,allow,port_allow_deny,no
T02,Student,Outside,TCP,22,deny,port_allow_deny,-
```

| Column | Meaning |
|---|---|
| ID | Unique test ID |
| Source, Destination | One of Student, Server, Management, DMZ, Outside, VPN |
| Proto, Port | TCP or UDP, 1 to 65535 |
| Expected | `allow` or `deny` |
| Group | `port_allow_deny` (25 tests), `dmz_isolation` (5), `vpn_scope` (5) |
| Service | `yes` if a service is really listening on the target, `no` if not, `-` for deny tests |

`load_policy` checks every row (required columns, known zones, protocol, port range, expected value, duplicate IDs) and stops with a clear error on a bad row. There are 35 tests: 12 allow and 23 deny.

### 7.3 How a probe works

- **TCP (Scapy):** send a SYN. SYN-ACK means `open`; RST means `closed` (the packet got through, nothing is listening); an ICMP error or no reply (2 s timeout, 2 tries) means `filtered`.
- **UDP (Scapy):** send a UDP packet (a real DNS query on port 53). A UDP reply is `open`; ICMP port unreachable (type 3, code 3) is `closed`; other ICMP or silence is `filtered`.

A timeout alone is not proof of a firewall block (the host may be off). The engine therefore pings each target first and records SKIP if it is down.

### 7.4 Where each probe runs

A test is only meaningful if the packet starts inside the source zone.

| Source zone | Probe runs on | Method |
|---|---|---|
| Management | Kali (local) | Scapy |
| Student | Seed Observer, `seed@10.10.10.10`, over SSH | Scapy via `probe_batch.py` |
| Outside | Seed Target, `seed@192.168.100.7`, over SSH | Scapy via `probe_batch.py` |
| VPN | Seed Target, through `tun0` | Scapy via `probe_batch.py` |
| DMZ | dmz-web, `nodi@172.16.50.10`, over SSH | bash `/dev/tcp` with `timeout 3` (exit 0 open, 1 closed, 124 filtered) |
| Server | Metasploitable2, `msfadmin@10.10.30.10`, over SSH | `nc -z`; old SSH algorithms enabled for this one VM |

### 7.5 Verdict rules

| Expected | Service | PASS when result is | Otherwise |
|---|---|---|---|
| allow | yes | `open` | FAIL |
| allow | no | `open` or `closed` | FAIL |
| deny | any | `filtered` | FAIL |

A **SKIP** is recorded when a test could not be evaluated (target down, tunnel or routes not ready). SKIP is excluded from compliance.

**Compliance = PASS / (PASS + FAIL) × 100.**

For allow tests with `Service = no`, a `closed` result passes with the note *"firewall allows it, but no service is listening"*: the policy question is whether the firewall blocks the path, not whether a service runs.

### 7.6 Order of a full run (`fullrun.py`)

1. Run Management, Student, DMZ and Server.
2. **Outside:** stop the tunnel on Seed Target, add four routes through 192.168.100.6 and check they exist, then run.
3. **VPN:** remove those routes, start OpenVPN, wait up to 40 s for a 10.8.0.x address on `tun0`, route three zones into `tun0`, run `vpn_guard`, then run the tests. (The Management route is pushed by the server.)
4. Stop the tunnel, count PASS, FAIL and SKIP, print compliance and save the run with the label `full run`.

`vpn_guard.py` refuses to continue unless `tun0` has a 10.8.0.x address and all four targets route through `tun0`. Without it, VPN tests could silently travel over the WAN and prove nothing.

## 8. Database

SQLite file: `engine/results/segmentlab.db` (created on the first run).

```sql
CREATE TABLE runs (
    id      INTEGER PRIMARY KEY AUTOINCREMENT,
    started TEXT NOT NULL,
    label   TEXT
);
CREATE TABLE results (
    run_id      INTEGER NOT NULL REFERENCES runs(id),
    test_id     TEXT NOT NULL,
    source      TEXT, destination TEXT, proto TEXT, port INTEGER,
    expected    TEXT, service TEXT,
    got         TEXT, verdict TEXT, note TEXT
);
```

One row in `runs` per execution; one row in `results` per test. Because history is stored, earlier runs can be reopened and compared without running the tests again.

## 9. Dashboard

A Flask application (`dashboard.py`) with a dark theme and local Matplotlib charts (no external chart library).

| Route | Purpose |
|---|---|
| `/` | Dashboard: latest metrics, charts, overview, recent runs |
| `/history` | All past runs with counts |
| `/run/<id>` | Detailed report for one run |
| `/export/<id>` | CSV download for one run |
| `/run-now` | Start a full test run from the UI |
| `/run-status.json` | Live status of a running test |
| `/chart/zones`, `/chart/verdicts` | Chart images |

The detail page lists Test ID, Source, Destination, Protocol, Port, Expected, Observed, Verdict and Note. The CSV export adds a Service column.

## 10. Installation and usage

> **Just want to see the dashboard?** No lab is needed: copy `demo/segmentlab-demo.db` to `engine/results/segmentlab.db` and run `python3 engine/dashboard.py` (Linux or macOS; on Windows use WSL).

### 10.1 Prepare Kali

```bash
git clone https://github.com/ivanaislam/segmentlab.git segmentlab
cd segmentlab
pip install -r requirements.txt
```

### 10.2 SSH keys

The engine logs in to the zone VMs with key-based SSH (no passwords in code).

```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_segmentlab -N ""           # Seed Observer, Seed Target, dmz-web
ssh-keygen -t rsa -b 2048 -f ~/.ssh/id_segmentlab_rsa -N ""   # Metasploitable2 (old SSH server)

ssh-copy-id -i ~/.ssh/id_segmentlab.pub seed@10.10.10.10
ssh-copy-id -i ~/.ssh/id_segmentlab.pub seed@192.168.100.7
ssh-copy-id -i ~/.ssh/id_segmentlab.pub nodi@172.16.50.10
ssh-copy-id -i ~/.ssh/id_segmentlab_rsa.pub \
    -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa \
    -o KexAlgorithms=+diffie-hellman-group14-sha1,diffie-hellman-group1-sha1 \
    msfadmin@10.10.30.10
```

The usernames above are the ones hard-coded in `engine.py`, `fullrun.py` and `vpn_guard.py`; change them there if your VMs use other accounts. Keep private keys out of the repository.

### 10.3 Copy the probe scripts

On **Seed Observer** and **Seed Target**, `probe.py` and `probe_batch.py` must be in the login user's home folder, Scapy must be installed, and passwordless `sudo` must work for `python3` (the probes need raw sockets):

```bash
scp -i ~/.ssh/id_segmentlab engine/probe.py engine/probe_batch.py seed@10.10.10.10:~/
scp -i ~/.ssh/id_segmentlab engine/probe.py engine/probe_batch.py seed@192.168.100.7:~/
```

### 10.4 VPN profile on Seed Target

Put the exported OpenVPN profile and a credentials file in the home folder of `seed` on Seed Target. The paths are set at the top of `fullrun.py`:

```python
OVPN = "~/fw-UDP4-1194-vpnuser-config.ovpn"
AUTH = "~/vpn-auth.txt"        # two lines: username, password. chmod 600. Never commit.
```

### 10.5 Check connectivity

```bash
cd engine
python3 targets.py            # prints UP or DOWN for every zone host
```

### 10.6 Run

```bash
cd engine
sudo python3 fullrun.py       # run all tests; saves a new run in the database
python3 dashboard.py          # http://127.0.0.1:5000
```

The engine runs under `sudo` (Scapy needs raw sockets); it finds your SSH keys through `SUDO_USER`, and `db.py` gives the database back to your normal user. **Run All Tests** on the dashboard starts `sudo python3 fullrun.py`, so the dashboard user needs passwordless sudo for that command, for example:

```
youruser ALL=(root) NOPASSWD: /usr/bin/python3 fullrun.py
```

### 10.7 Start-up order for the lab

pfSense, Debian switch, then dmz-web, Metasploitable2, Seed Observer, Seed Target and Kali. Confirm `python3 targets.py` shows every host UP before a full run.

## 11. Results

**Run #7 (24 Nov 2026, full run): 35 tests, 35 PASS, 0 FAIL, 0 SKIP, compliance 100%.**

| Source zone | Tests |
|---|---|
| Student | 12 |
| Outside | 6 |
| VPN | 5 |
| DMZ | 5 |
| Management | 4 |
| Server | 3 |

Of the 35 results, 7 were `open` (permitted paths with a listening service), 5 were `closed` (allowed by the firewall, nothing listening) and 23 were `filtered` (prohibited paths silently dropped).

| Run | Date | Total | PASS | FAIL | SKIP |
|---|---|---|---|---|---|
| #1 | 2026-11-19 | 27 | 26 | 1 | 0 |
| #2 | 2026-11-19 | 33 | 26 | 2 | 5 |
| #3 | 2026-11-24 | 33 | 31 | 2 | 0 |
| #4 | 2026-11-24 | 33 | 33 | 0 | 0 |
| #5 | 2026-11-24 | 12 | 12 | 0 | 0 |
| #6 | 2026-11-24 | 35 | 35 | 0 | 0 |
| #7 | 2026-11-24 | 35 | 35 | 0 | 0 |

(Run #5 is a Student-only run of 12 tests.)

![Dashboard showing 35 tests, 35 passed, 0 failed, compliance 100%](images/dashboard.png)

*Figure: Dashboard after Run #7.*

![Run history table listing runs 2 to 7](images/recent-runs.png)

*Figure: Latest run overview and recent runs.*

![Run 7 detailed report with each test, expected and observed result](images/run-7-report.png)

*Figure: Detailed report for Run #7 (first rows).*

**About the early FAILs.** The FAILs in Runs #2 and #3 were tests T21 and T24. In `policy.csv` their expected result was changed from *allow* to *deny* to match the firewall rules (DNS is allowed only to the firewall, and only HTTP 80 is forwarded to the DMZ). The five SKIPs in Run #2 were VPN tests, because the tunnel did not come up. This shows the tool catching a mismatch between the written policy and the firewall.

### Manual checks before automation

Before the engine existed, the same paths were checked by hand with `nc -zv`. The engine automates exactly these checks.

![Student zone: port 80 to the DMZ succeeded; port 22 to DMZ, Server and Management timed out](images/manual-test-student.png)

*Figure: Student zone. HTTP to the DMZ works; SSH to the DMZ, Server and Management times out.*

![Management zone: ping and SSH to Server work; MySQL 3306 to Server times out](images/manual-test-management.png)

*Figure: Management zone. SSH to the Server works; MySQL (3306) from Management is blocked.*

## 12. Threat model

| # | Threat | Mitigation | Evidence |
|---|---|---|---|
| T1 | Outside attacker reaches internal networks | WAN allows only the HTTP 80 forward to `DMZ_WEB`; default deny | Outside tests; manual SSH from Seed Target timed out |
| T2 | Compromised Student host moves to Server or Management | Student rules allow only web and DNS; default deny | Student tests (12 of 35) |
| T3 | Compromised web server attacks internal systems | DMZ may reach only `SERVER_DB` on 3306 | DMZ tests; port 3306 open, port 22 blocked |
| T4 | Server zone starts outbound connections | SERVER interface has one logged block rule | Server tests |
| T5 | Stolen VPN credentials give wide access | Pushed route and rules limited to Management | VPN tests; SSH to Server and Student timed out |
| T6 | Wrong rule order opens a path | Specific allows first, logged default deny last | Found and fixed during the build; re-checked every run |
| T7 | A rule change breaks policy unnoticed | Policy written as repeatable tests with stored history | Run history |
| T8 | VLAN hopping through untagged trunk frames | `vlan_default_pvid 0` drops untagged frames | Configuration documented; hopping experiment not yet recorded |
| T9 | Attacker on Management reads admin traffic | Management limited to SSH/HTTPS and ICMP | pfSense web page still uses HTTP |
| T10 | Vulnerable lab hosts exposed outside the lab | Private VirtualBox networks only | Design choice, not a tested control |

## 13. Troubleshooting

| Problem | Likely cause | Fix |
|---|---|---|
| VLAN switch setup fails | Typing errors in interface or bridge options | Correct names; check with `bridge vlan show` |
| Switch loses its config after reboot | Bridge created by hand | Use the systemd oneshot service |
| pfSense web page times out but ping works | Virtual NIC hardware offload | Disable checksum, TSO and LRO offload |
| Allow tests from Student time out | Deny rule above the allow rules | Put specific allows before the final block |
| HTTP test times out | dmz-web is powered off or Nginx stopped | Check the host and service first (`python3 targets.py`) |
| DNS rule fails | Rule covers TCP only | Include UDP as well |
| Rule has no effect | Rule saved on the wrong interface | Select the correct zone before saving |
| OpenVPN certificate errors | Wrong certificate purpose, or VM clock offset | Recreate certificates; fix the clock |
| Client rejects `data-ciphers` | Old OpenVPN 2.4.12 client | Export the client profile in Legacy mode |
| Dashboard template error | Duplicate Jinja block declarations | Keep a single layout block |
| `__pycache__` permission error | Folder owned by root after `sudo` | `sudo chown -R $USER .` |
| VPN tests all SKIP | Tunnel did not come up | Check the `.ovpn` path, the credentials file and the pfSense OpenVPN service |

## 14. Security notes and known limitations

- **A 100% result applies only to the 35 test cases.** It does not prove that no other path, port or protocol is open.
- **Isolation.** Keep Metasploitable2 and any vulnerable system on isolated networks behind the firewall.
- **Secrets.** Never commit passwords, private keys, `.ovpn` profiles or pfSense XML backups.
- **Dashboard.** It runs on the Flask development server and binds to `0.0.0.0:5000`. Use it only on a trusted network.
- **Sudo.** The dashboard starts `fullrun.py` with `sudo`, which needs a narrow passwordless sudo rule.
- **pfSense web interface** still uses HTTP; enabling HTTPS is planned.
- **UDP deny tests are weaker evidence than TCP.** A silent UDP service looks the same as a dropped packet, so both are reported as `filtered`.
- **Known issue in `probe_batch.py`:** it calls `tcp_probe` for every job and ignores the protocol field, so the UDP test T21 (Student to Outside, UDP 53) is sent as a TCP SYN to port 53 from the Student zone. The result still matches the *deny* rule, but UDP DNS is not exercised. Fix: call `run_probe(j["ip"], j["port"], j.get("proto", "TCP"))` and pass the protocol in the job list.
- **Not performed and therefore not claimed:** subnet-wide port scans, password guessing, ARP spoofing, VLAN hopping against the trunk, a completed fault-injection campaign.

## 15. Future work

- Fix the protocol handling in `probe_batch.py` and re-run.
- Enable HTTPS on the pfSense web interface and key-based SSH everywhere.
- Add anti-spoofing rules and run a VLAN-hopping experiment.
- Add controlled fault-injection experiments (remove or reorder a rule, then confirm the engine reports FAIL), restoring snapshots between them.
- Add more tests (more ports, UDP services) and a scheduled run.
- Add an ER diagram and data dictionary for the database, and screenshots of the topology, firewall rules, VPN and dashboard under `docs/images/`.
