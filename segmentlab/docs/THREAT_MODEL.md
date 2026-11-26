# Threat Model

SegmentLab's main concern is **lateral movement**: a compromised machine in one zone reaching systems in another zone that it has no business reaching. This model is a design-level analysis of the lab and its firewall policy. It is **not** a penetration test.

## Diagram

![SegmentLab threat model: trust boundaries, data paths and threats T1 to T10](diagrams/threat-model.png)

*Dashed boxes are trust boundaries, green lines are allowed paths, the red dashed line is blocked by default deny, the blue dashed line is the VPN tunnel and red circles mark threats T1 to T10. The editable source is [`diagrams/threat-model.drawio`](diagrams/threat-model.drawio) (open it at app.diagrams.net).*

## What is protected

- The **Server zone** (Metasploitable2, MySQL on port 3306), which holds the data and is intentionally vulnerable.
- The **Management zone** and the **pfSense firewall**: control of either gives control of the whole network.
- The **DMZ web server**, because it is the only system reachable from Outside.
- **Firewall backups and VPN client profiles**, which contain sensitive settings.

## Who attacks, and from where

| Actor | Starting position | Goal |
|---|---|---|
| External attacker | Outside (WAN) | Reach the DMZ web server, then move inward |
| Compromised Student host | Student VLAN 10 | Reach Server or Management |
| Compromised DMZ web server | DMZ | Reach the database and other internal zones |
| Stolen VPN credentials | VPN tunnel 10.8.0.0/24 | Reach more than the Management subnet |

## Attack paths

```mermaid
flowchart LR
    T1["Outside attacker (T1)"] -->|"allowed: HTTP 80"| WEB["dmz-web"]
    T1 -.->|"blocked"| IN1["Student, Server, Management"]
    T2["Student host (T2)"] -->|"allowed: web, DNS"| WEB2["DMZ and internet"]
    T2 -.->|"blocked"| IN2["Server, Management"]
    T3["Web server (T3)"] -->|"allowed: TCP 3306 only"| DB["Database"]
    T3 -.->|"blocked"| IN3["Student, Management, everything else"]
    T5["VPN credentials (T5)"] -->|"allowed: SSH, HTTPS, ping"| MG["Management"]
    T5 -.->|"blocked"| IN5["Server, Student"]
```

## Threats, defences and evidence

| # | Threat | Defence | Evidence |
|---|---|---|---|
| T1 | Outside attacker reaches internal networks | WAN allows only the port 80 forward to `DMZ_WEB`; default deny | T09, T10, T24, T32, T33 filtered; T08 open as designed; manual SSH from Seed Target timed out |
| T2 | Compromised Student host moves to Server or Management | Student rules allow only web and DNS; logged default deny | T02, T04 to T07, T34, T35 filtered; T03 open as designed |
| T3 | Compromised web server attacks internal systems | DMZ may reach only `SERVER_DB` on TCP 3306 | T12, T13, T14, T31 filtered; T11 (3306) open as designed |
| T4 | Server zone starts outbound connections (exfiltration, reverse shell) | SERVER interface has one logged block rule | T17, T29, T30 filtered |
| T5 | Stolen VPN credentials give wide access | Pushed route and rules limited to Management | T19, T20, T28 filtered; T18 open as designed; SSH to Server and Student timed out through the tunnel |
| T6 | Wrong rule order silently opens a path | Specific allows first, logged default deny last | Found and fixed during the build (Day 8); re-checked in every run |
| T7 | A rule change breaks the policy unnoticed | Policy written as repeatable tests with stored history | Runs #2 and #3 flagged T21 and T24; Runs #4 to #7 have 0 FAIL |
| T8 | VLAN hopping through untagged trunk frames | `vlan_default_pvid 0` drops untagged frames on the trunk | Configuration documented; the hopping experiment is **not yet recorded** |
| T9 | Attacker on Management reads admin traffic | Management limited to SSH/HTTPS and ICMP | The pfSense web page still uses HTTP (HTTPS planned) |
| T10 | Vulnerable lab hosts exposed outside the lab | Private VirtualBox networks only | Design choice, not a tested control |

## Residual risks

- The pfSense web interface still uses HTTP, so admin traffic on the Management network can be read in transit (T9).
- Anti-spoofing controls are not part of the documented design, and the VLAN-hopping experiment is still planned (T8).
- The tests cover 35 configured cases. Paths and protocols outside them are not verified.
- A timeout is not proof of a block. The engine separates *filtered* from *closed* and pings the target first, but host availability must still be checked.
- The database port opened for the web server is a deliberate trade-off: it limits damage, but a compromised web server could still send queries to the database. The database needs limited privileges and strong credentials of its own.
- The Flask dashboard uses the development server and binds to `0.0.0.0:5000`. Keep it on the trusted Management network.

**Out of scope:** denial of service, physical access, attacks on VirtualBox itself, and attacks through the Windows host.
