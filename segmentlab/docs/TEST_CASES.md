# The 35 Test Cases

Each row of `engine/policy.csv` is one test. The engine sends a probe from inside the **source** zone to the **destination** zone and compares what happened with what the security policy says should happen.

**How to read the table**

- **Expected** is the policy: `allow` (the firewall should let it through) or `deny` (the firewall should silently drop it).
- **Observed** is what the probe saw: `open` (reached a running service), `closed` (the packet got through, but nothing was listening) or `filtered` (the packet was dropped, no answer).
- **Verdict** is PASS when observed matches expected. For an `allow` test, both `open` and `closed` are a PASS when no service is expected to be listening. For a `deny` test only `filtered` is a PASS.

The results below are from **Run #7** (24 Nov 2026): **35 PASS, 0 FAIL, 0 SKIP**.

## Port allow / deny (25 tests)

| Test | What it checks | Expected | Observed | Verdict |
|---|---|---|---|---|
| T01 | Student can reach Outside on TCP HTTP (80) | allow | closed | PASS |
| T02 | Student must NOT reach Outside on TCP SSH (22) | deny | filtered | PASS |
| T03 | Student can reach DMZ on TCP HTTP (80) | allow | open | PASS |
| T04 | Student must NOT reach DMZ on TCP SSH (22) | deny | filtered | PASS |
| T05 | Student must NOT reach Server on TCP SSH (22) | deny | filtered | PASS |
| T06 | Student must NOT reach Server on TCP MySQL database (3306) | deny | filtered | PASS |
| T07 | Student must NOT reach Management on TCP SSH (22) | deny | filtered | PASS |
| T08 | Outside can reach DMZ on TCP HTTP (80) | allow | open | PASS |
| T09 | Outside must NOT reach DMZ on TCP SSH (22) | deny | filtered | PASS |
| T10 | Outside must NOT reach Server on TCP SSH (22) | deny | filtered | PASS |
| T15 | Management can reach Server on TCP SSH (22) | allow | open | PASS |
| T16 | Management can reach DMZ on TCP SSH (22) | allow | open | PASS |
| T17 | Server must NOT reach Management on TCP SSH (22) | deny | filtered | PASS |
| T21 | Student must NOT reach Outside on UDP DNS (53) | deny | filtered | PASS |
| T22 | Student can reach Outside on TCP HTTPS (443) | allow | closed | PASS |
| T23 | Student can reach DMZ on TCP HTTPS (443) | allow | closed | PASS |
| T24 | Outside must NOT reach DMZ on TCP HTTPS (443) | deny | filtered | PASS |
| T25 | Management can reach Server on TCP HTTPS (443) | allow | closed | PASS |
| T26 | Management can reach Student on TCP SSH (22) | allow | open | PASS |
| T29 | Server must NOT reach Student on TCP SSH (22) | deny | filtered | PASS |
| T30 | Server must NOT reach DMZ on TCP SSH (22) | deny | filtered | PASS |
| T32 | Outside must NOT reach Management on TCP SSH (22) | deny | filtered | PASS |
| T33 | Outside must NOT reach Student on TCP SSH (22) | deny | filtered | PASS |
| T34 | Student must NOT reach Server on TCP HTTP (80) | deny | filtered | PASS |
| T35 | Student must NOT reach Management on TCP HTTP (80) | deny | filtered | PASS |

## DMZ and Server isolation (5 tests)

| Test | What it checks | Expected | Observed | Verdict |
|---|---|---|---|---|
| T11 | DMZ can reach Server on TCP MySQL database (3306) | allow | open | PASS |
| T12 | DMZ must NOT reach Server on TCP SSH (22) | deny | filtered | PASS |
| T13 | DMZ must NOT reach Student on TCP SSH (22) | deny | filtered | PASS |
| T14 | DMZ must NOT reach Management on TCP SSH (22) | deny | filtered | PASS |
| T31 | DMZ must NOT reach Outside on TCP HTTP (80) | deny | filtered | PASS |

## VPN scope (5 tests)

| Test | What it checks | Expected | Observed | Verdict |
|---|---|---|---|---|
| T18 | VPN can reach Management on TCP SSH (22) | allow | open | PASS |
| T19 | VPN must NOT reach Server on TCP SSH (22) | deny | filtered | PASS |
| T20 | VPN must NOT reach Student on TCP SSH (22) | deny | filtered | PASS |
| T27 | VPN can reach Management on TCP HTTPS (443) | allow | closed | PASS |
| T28 | VPN must NOT reach DMZ on TCP SSH (22) | deny | filtered | PASS |

## Notes

- Tests from **Outside to the DMZ** target the pfSense WAN address (192.168.100.6), because the web server is published through a port forward.
- **Closed results (T01, T22, T23, T25, T27)** are allowed by the firewall, but no service listens on that port (for example HTTPS on the web server). The engine records the note *"firewall allows it, but no service is listening"* and still passes the test, because the question is whether the firewall blocks the path.
- **T21** (Student to Outside, UDP 53) is currently sent as a TCP SYN to port 53 by `probe_batch.py`, which ignores the protocol column. The result still matches the deny rule, but it does not exercise UDP DNS. See *Known limitations* in the [Technical Manual](TECHNICAL_MANUAL.md#14-security-notes-and-known-limitations).
- Tests T21 and T24 were *allow* in the first version of the policy and were corrected to *deny* to match the firewall rules. That is why Runs #2 and #3 showed two failures and Runs #4 to #7 show none.
