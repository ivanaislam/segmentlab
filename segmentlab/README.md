<div align="center">

# 🛡️ SegmentLab

### Build a segmented network. Write the security policy. Prove it works.

[![Tests](https://img.shields.io/badge/policy%20tests-35%2F35%20passed-2ea44f)](docs/TEST_CASES.md)
[![Compliance](https://img.shields.io/badge/compliance-100%25-2ea44f)](#-results)
[![Python](https://img.shields.io/badge/python-3-3776AB?logo=python&logoColor=white)](engine)
[![Scapy](https://img.shields.io/badge/probes-Scapy-orange)](docs/TECHNICAL_MANUAL.md#7-the-validation-engine)
[![Flask](https://img.shields.io/badge/dashboard-Flask-000000?logo=flask)](docs/TECHNICAL_MANUAL.md#9-dashboard)
[![pfSense](https://img.shields.io/badge/firewall-pfSense-212121)](docs/TECHNICAL_MANUAL.md#4-building-the-lab-network)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

![SegmentLab dashboard after Run #7](docs/images/dashboard.png)

</div>

## 🧭 What is SegmentLab?

**In plain words:** imagine an office building where every room has a guard at the door and a written list of who may enter. SegmentLab builds that "building" as a virtual computer network, and then sends an automatic inspector to every door to check that **each guard really follows the list**.

**In technical words:** SegmentLab is a virtual enterprise network (VLANs, DMZ, OpenVPN, default-deny **pfSense** firewall) plus a **Python + Scapy** validation platform. The security policy is written as 35 test cases. The engine probes every path from inside the correct zone, compares *expected* with *observed* behaviour, stores each run in **SQLite**, and shows compliance on a **Flask** dashboard.

> 👋 **New to networking?** Start with the **[Beginner Guide](docs/BEGINNER_GUIDE.md)**. It explains every term and shows how to run the project step by step.

## 📑 Contents

- [Why this project](#-why-this-project)
- [Features](#-features)
- [Network architecture](#-network-architecture)
- [How the testing works](#-how-the-testing-works)
- [Results](#-results)
- [Documentation](#-documentation)
- [Quick start](#-quick-start)
- [Repository layout](#-repository-layout)
- [Technology](#-technology)
- [Security notes and limitations](#-security-notes-and-limitations)
- [Future work](#-future-work)
- [Team](#-team)

## 🎯 Why this project

Writing firewall rules is not enough. A wrong rule can silently expose a database, and checking by hand is slow and inconsistent. SegmentLab answers one question with evidence:

> **Does the network really behave the way the security policy says it should?**

## ✨ Features

- **Segmented network:** six zones (Student, Server, Management, DMZ, Outside, VPN) separated by real **IEEE 802.1Q VLANs**.
- **Default-deny firewall:** pfSense with a few explicit allow rules per zone and a logged block at the end.
- **DMZ:** the public web server sits on its own interface, so a hacked web server does not give access to the inner network.
- **Remote-access VPN:** OpenVPN that reaches the Management zone **only**.
- **Automated validation:** 35 policy tests, run from inside each zone, with Scapy, `nc` and bash probes.
- **Honest verdicts:** `PASS`, `FAIL` or `SKIP`. A switched-off host is never mistaken for a firewall block.
- **History and reports:** every run is stored in SQLite, with a dashboard, per-run report and CSV export.
- **Full documentation:** beginner guide, build walkthrough with real screenshots, technical manual, threat model.

## 🗺️ Network architecture

```mermaid
flowchart TB
    OUT["Outside (wan-sim)<br/>192.168.100.0/24<br/>Seed Target .7, VPN client"]
    DMZ["DMZ 172.16.50.0/24<br/>dmz-web (Nginx) .10"]
    PF{{"pfSense<br/>firewall, router, OpenVPN<br/>default deny, logged"}}
    SW["Debian VLAN switch<br/>802.1Q trunk"]
    STU["Student VLAN 10<br/>10.10.10.0/24"]
    SRV["Server VLAN 30<br/>10.10.30.0/24<br/>Metasploitable2"]
    MGT["Management VLAN 99<br/>10.10.99.0/24<br/>Kali"]

    OUT -- "WAN: HTTP 80 forward only" --> PF
    OUT -. "OpenVPN tunnel 10.8.0.0/24<br/>Management only" .-> PF
    PF --> DMZ
    PF -- "tagged trunk" --- SW
    SW --- STU
    SW --- SRV
    SW --- MGT
```

Every path between zones passes through pfSense, so the policy is enforced in one place.

| Zone | VLAN | Subnet | What it may do |
|---|---|---|---|
| Student | 10 | 10.10.10.0/24 | Web and DNS only. No access to Server or Management |
| Server | 30 | 10.10.30.0/24 | Starts no connections |
| Management | 99 | 10.10.99.0/24 | Administers other systems (SSH, HTTPS) |
| DMZ | own interface | 172.16.50.0/24 | Web server reaches the database on TCP 3306 only |
| Outside | n/a | 192.168.100.0/24 | Reaches the web server on HTTP 80 only |
| VPN | n/a | 10.8.0.0/24 | Reaches Management only |

📐 More diagrams: [Threat model diagram](docs/diagrams/threat-model.png) · [editable draw.io file](docs/diagrams/threat-model.drawio)

## ⚙️ How the testing works

```mermaid
flowchart LR
    A["policy.csv<br/>35 test cases"] --> B["Probe from inside<br/>the source zone"]
    B --> C["Observed:<br/>open, closed or filtered"]
    C --> D{"Expected<br/>vs observed"}
    D --> E["PASS / FAIL / SKIP"]
    E --> F[("SQLite<br/>run history")]
    F --> G["Flask dashboard<br/>report and CSV"]
```

| Observed | Meaning |
|---|---|
| `open` | The packet got through and a service answered |
| `closed` | The packet got through, but nothing was listening |
| `filtered` | The packet was silently dropped, which is how a firewall block looks from outside |

A **deny** test passes only on `filtered`. An **allow** test passes on `open` (or `closed` when no service is expected). Details: [Technical Manual, section 7](docs/TECHNICAL_MANUAL.md#7-the-validation-engine).

## 📊 Results

**Run #7: 35 tests · 35 PASS · 0 FAIL · 0 SKIP · compliance 100%**
Compliance = PASS ÷ (PASS + FAIL). It covers the 35 configured test cases only; it is not proof that no other path exists.

| Run | Date | Total | PASS | FAIL | SKIP |
|---|---|---|---|---|---|
| #1 | 2026-11-19 | 27 | 26 | 1 | 0 |
| #2 | 2026-11-19 | 33 | 26 | 2 | 5 |
| #3 | 2026-11-24 | 33 | 31 | 2 | 0 |
| #4 | 2026-11-24 | 33 | 33 | 0 | 0 |
| #5 | 2026-11-24 | 12 | 12 | 0 | 0 |
| #6 | 2026-11-24 | 35 | 35 | 0 | 0 |
| #7 | 2026-11-24 | 35 | 35 | 0 | 0 |

The two early failures (T21, T24) came from a policy expectation that did not match the written firewall rules; it was corrected. The five SKIPs in Run #2 were VPN tests, because the tunnel did not come up.

| Dashboard | Run history | Run #7 report |
|---|---|---|
| ![Dashboard](docs/images/dashboard.png) | ![Recent runs](docs/images/recent-runs.png) | ![Run 7 report](docs/images/run-7-report.png) |

| Firewall rules (Student zone) | VPN server | Manual check from the Student zone |
|---|---|---|
| ![STUDENT rules](docs/images/pfsense-student-rules.png) | ![OpenVPN](docs/images/openvpn-server.png) | ![nc tests](docs/images/manual-test-student.png) |

## 📚 Documentation

| I want to... | Read |
|---|---|
| Understand the project without any networking background | **[Beginner Guide](docs/BEGINNER_GUIDE.md)** |
| Rebuild the lab step by step, with screenshots | **[Build Walkthrough](docs/BUILD_WALKTHROUGH.md)** |
| See how everything works in detail | **[Technical Manual](docs/TECHNICAL_MANUAL.md)** |
| See all 35 tests and their results | **[Test Cases](docs/TEST_CASES.md)** |
| Understand the attacks considered and the defences | **[Threat Model](docs/THREAT_MODEL.md)** |
| Present the project | [Slides (PDF)](docs/presentation/SegmentLab_Presentation.pdf) · [Slides (PPTX)](docs/presentation/SegmentLab_Presentation.pptx) |

## 🚀 Quick start

### Option A: See it working in one minute (no lab needed)

The repo includes the real test history (7 runs, 208 results), so anyone can open the dashboard without building the lab. Needs Python 3 on Linux or macOS (on Windows use WSL).

```bash
git clone https://github.com/ivanaislam/segmentlab.git
cd segmentlab
pip install flask matplotlib

cp demo/segmentlab-demo.db engine/results/segmentlab.db
python3 engine/dashboard.py        # then open http://127.0.0.1:5000
```

### Option B: Run the real tests on the lab

You need the lab network first. Follow the [Build Walkthrough](docs/BUILD_WALKTHROUGH.md). Then, on the **Kali (Management)** VM:

```bash
pip install -r requirements.txt

cd engine
python3 targets.py            # 1. every lab machine should say UP
sudo python3 fullrun.py       # 2. run all 35 tests
python3 dashboard.py          # 3. open http://127.0.0.1:5000
```

SSH keys, probe scripts, the VPN profile and every other setup detail are in the [Technical Manual, section 10](docs/TECHNICAL_MANUAL.md#10-installation-and-usage).

### What each person can do

| You are... | You can... | You need |
|---|---|---|
| Anyone | Read the project, see all screenshots and results | A browser |
| A beginner | Open the dashboard with the real results (Option A) | Python 3 on Linux/macOS |
| A student or admin | Rebuild the whole lab and re-run the tests (Option B) | VirtualBox, 16 GB RAM, installers for pfSense, Debian, Kali, SEED and Metasploitable2 (not included in this repo) and a few hours |

## 📁 Repository layout

```
segmentlab/
├── README.md                    you are here
├── LICENSE
├── requirements.txt
├── docs/
│   ├── BEGINNER_GUIDE.md        plain-language explanation
│   ├── BUILD_WALKTHROUGH.md     day-by-day build with screenshots
│   ├── TECHNICAL_MANUAL.md      full technical manual
│   ├── TEST_CASES.md            all 35 tests with results
│   ├── THREAT_MODEL.md          threats, defences, evidence
│   ├── diagrams/                threat model (PNG and draw.io)
│   ├── images/                  screenshots
│   └── presentation/            slides (PPTX and PDF)
├── scripts/
│   ├── switch-up.sh             VLAN switch (Linux bridge) setup
│   └── segmentlab-switch.service  runs the script at boot
├── demo/
│   └── segmentlab-demo.db       real test history, to try the dashboard without the lab
└── engine/
    ├── fullrun.py               runs all six zones and saves the run
    ├── engine.py                runs the tests of one source zone
    ├── policy.csv               the 35 test cases
    ├── policy.py                loads and validates policy.csv
    ├── targets.py               one test host per zone
    ├── probe.py                 Scapy TCP and UDP probes
    ├── probe_batch.py           runs on the remote VMs
    ├── probe_nc.py              nc probe over SSH (Server zone)
    ├── runner.py                PASS / FAIL logic
    ├── vpn_guard.py             checks the VPN tunnel is really up
    ├── db.py                    SQLite storage
    ├── dashboard.py             Flask dashboard
    └── results/                 the SQLite database is created here
```

## 🧰 Technology

| Area | Tools |
|---|---|
| Virtualisation | Oracle VirtualBox (NAT Network, internal networks) |
| Firewall, router, VPN | pfSense 2.9.0 Community Edition, OpenVPN |
| Switching | Debian + Linux bridge with VLAN filtering (IEEE 802.1Q) |
| Test machines | Kali Linux, SEED VMs, Metasploitable2, Debian + Nginx |
| Engine | Python 3, Scapy, `nc`, bash `/dev/tcp`, SSH |
| Storage and UI | SQLite, Flask, Matplotlib |

## ⚠️ Security notes and limitations

- **Lab use only.** The lab contains an intentionally vulnerable machine (Metasploitable2). Keep it on isolated, private networks behind the firewall.
- **100% means 35 of 35 tested cases behaved correctly.** Other ports, protocols and attacks were not tested.
- **Never commit secrets:** passwords, private SSH keys, `.ovpn` profiles and pfSense XML backups. The `.gitignore` already excludes them.
- The dashboard uses the Flask development server and binds to `0.0.0.0:5000`; use it only on a trusted network.
- Known issue: `probe_batch.py` sends the UDP test T21 as a TCP probe (see the [Technical Manual](docs/TECHNICAL_MANUAL.md#14-security-notes-and-known-limitations)).
- Not performed and therefore not claimed: subnet-wide scans, password guessing, ARP spoofing, VLAN hopping and a fault-injection campaign.

## 🔮 Future work

- Fix protocol handling in `probe_batch.py` and re-run.
- HTTPS for the pfSense web interface, key-only SSH, anti-spoofing rules.
- A VLAN-hopping experiment and controlled fault injection (change a rule, confirm the engine reports `FAIL`).
- More test cases and scheduled runs.

## 👥 Team

**Sadia Tabassum Nodi · Aparna Kundu · Ivana Islam Bubly**
Department of Cyber Security Engineering, University of Frontier Technology, Bangladesh.
Supervisor: **Md. Masud Rana**, Lecturer.
Course project: Network and Internet Security.

## 📄 License

Released under the [MIT License](LICENSE).
