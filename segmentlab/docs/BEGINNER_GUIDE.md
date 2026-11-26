# SegmentLab for Beginners

You do not need to be a network expert to understand this project. This page explains it in plain words.

## The idea in one minute

Think of a **big office building** with locked rooms:

- The **reception** is open to visitors (this is the *web server*).
- The **accounts room** holds the money (this is the *database server*).
- The **manager's office** controls everything (this is the *management* room).
- The **staff area** is where ordinary employees sit (this is the *student* zone).

A **security guard** stands at every door and has a written list of who may go where. If a person is not on the list for that door, the guard stops them.

SegmentLab does two things:

1. **It builds this "building" as a virtual computer network**, with a software security guard (a *firewall*).
2. **It checks the guard's work automatically.** A Python program walks to every door, tries to get through, and writes down whether the guard let it happen. Then it compares the result with the rules. If everything matches, the test passes.

The result: **35 doors tested, 35 behaved exactly as the rules say** (100%).

## Words you will see

| Word | Plain meaning |
|---|---|
| **Network** | Computers connected so they can talk |
| **Zone** | A group of computers with the same level of trust (Student, Server, Management, DMZ, Outside) |
| **Firewall** | The security guard. It looks at every message between zones and allows or blocks it using rules. Here it is **pfSense** |
| **Default deny** | "If nobody said you may enter, you may not." Everything is blocked unless a rule allows it |
| **VLAN** | A way to split one physical switch into several separate networks, like putting up walls inside one big room |
| **DMZ** | A separate zone for the public web server. If it is hacked, the attacker is still outside the inner network |
| **VPN** | A private, encrypted tunnel across the internet, so an administrator can work from outside as if inside |
| **Port** | A numbered door on a computer. Web is 80, remote login (SSH) is 22, database is 3306 |
| **Probe** | A small test message sent to see if a port answers |
| **Scapy** | A Python tool that builds and sends such test messages |
| **PASS / FAIL / SKIP** | PASS: it behaved as the rules say. FAIL: it did not. SKIP: the test could not be done (for example the target computer was off) |
| **Compliance** | The percentage of tests that passed: PASS ÷ (PASS + FAIL) |

## The network, simply

```mermaid
flowchart LR
    Internet(("Outside / Internet")) --> FW{{"Firewall (pfSense)<br/>the security guard"}}
    FW --> DMZ["DMZ<br/>public web server"]
    FW --> Student["Student zone"]
    FW --> Server["Server zone<br/>database"]
    FW --> Mgmt["Management zone<br/>admin PC"]
    Internet -. "VPN tunnel<br/>admin only" .-> FW
```

Every message between zones must pass the firewall. Nothing can walk around it.

## What each zone may do

| Zone | What it may do | What it may not do |
|---|---|---|
| **Outside** (internet) | Visit the public website (port 80) | Reach anything inside |
| **Student** | Browse the web, use DNS | Reach the Server or Management zone |
| **DMZ** (web server) | Ask the database for data (port 3306 only) | Reach anything else |
| **Server** (database) | Answer questions | Start any connection itself |
| **Management** (admin) | Log in to other machines (SSH/HTTPS) | Everything else |
| **VPN** (remote admin) | Reach the Management zone | Reach Student or Server |

## What you see on the dashboard

![The SegmentLab dashboard](images/dashboard.png)

- **Total Tests / Passed / Failed:** the numbers for the latest run. Green is good.
- **Compliance 100%:** every tested rule behaved as the policy says.
- **Tests by Source Zone:** how many tests started in each zone.
- **Verdict Distribution:** the PASS / FAIL split as a pie chart.
- **Run History:** every run is saved, so you can compare today with yesterday.
- **View Full Report:** one row per test with expected and observed result.
- **Export CSV:** download the report for Excel.

![A detailed run report](images/run-7-report.png)

## See it without building anything

The repo contains the real results of the project. On a Linux or macOS computer with Python 3 (on Windows, use WSL):

```bash
git clone https://github.com/ivanaislam/segmentlab.git
cd segmentlab
pip install flask matplotlib
cp demo/segmentlab-demo.db engine/results/segmentlab.db
python3 engine/dashboard.py
```

Then open `http://127.0.0.1:5000` in a browser. You will see the dashboard, the run history and every test report, exactly as in the screenshots.

## Run it yourself (short version)

You need the lab running first (see the [Build Walkthrough](BUILD_WALKTHROUGH.md)). Then, on the Kali machine:

1. Open a terminal and go to the project folder:
   ```bash
   cd segmentlab/engine
   ```
2. Check that all lab machines are switched on:
   ```bash
   python3 targets.py
   ```
   Every zone should say `UP`.
3. Run all 35 tests:
   ```bash
   sudo python3 fullrun.py
   ```
   Wait until you see `TOTAL: 35 PASS, 0 FAIL, 0 SKIP`.
4. Open the dashboard:
   ```bash
   python3 dashboard.py
   ```
   Then open `http://127.0.0.1:5000` in a browser.

You can also press the blue **Run All Tests** button on the dashboard instead of step 3.

## Common questions

**Why does a test say "closed" but still PASS?**
"Closed" means the message got through the firewall, but no program was waiting on that port (for example nobody runs HTTPS on the web server). The rule said *allow*, and the firewall did allow it, so the test passes. The test checks the guard, not the program behind the door.

**Why does a blocked test say "filtered"?**
The firewall silently drops blocked messages, so the test gets no answer at all. "No answer" is how a block looks from outside.

**Does 100% mean the network is perfectly secure?**
No. It means the 35 things we tested behaved correctly. Other ports, other protocols and other attacks were not tested. This is explained honestly in the [Technical Manual](TECHNICAL_MANUAL.md#14-security-notes-and-known-limitations).

**Why is the database reachable from the DMZ at all?**
The web server needs data from the database, so exactly one path (port 3306, from the web server only) is open. Everything else from the DMZ is blocked. This limits the damage if the web server is hacked, but the database also needs its own protection, such as limited user rights and strong passwords.

**Is it safe to run?**
Only inside the isolated virtual lab. The lab contains an intentionally vulnerable machine (Metasploitable2). Never connect it to a real network.
