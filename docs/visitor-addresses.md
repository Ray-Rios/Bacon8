# Real visitor addresses

**Today the hub can't tell visitors apart, and it copes.** `/admin/security` shows Docker's own address for every visitor. That stays so: the
owner doesn't want real addresses stored (2027-01-01). Nothing else depends on it.

**Why the address is lost.** Docker Desktop forwards ports from Windows into its VM by proxying each connection, so every visitor
reaches ingress-nginx from `192.168.65.3`. No setting inside the cluster can recover an address that never arrives.

**What that costs**: the Block buttons, the honeypot and the automatic blocks can't act on anyone (that one address is never blocked,
because it is everyone), and the security page can't say who did what.

**What it doesn't cost**, because the hub knows the address names no one (`Bacon8.Security.blockable_ip?/1`):

- Wrong passwords are throttled per account, not per address.
- A signed-in player's API requests are counted per player; anonymous ones share a limit 20 times larger (`RateLimitPlug`).
- Registration allows 100 accounts an hour for the shared address, and 5 for a real one.

**How the hub reads an address**: `Bacon8Web.ClientIP` is the endpoint's first plug and the only code that reads forwarding headers
(BACON8.md §6 invariant 19). It believes `X-Real-IP` (else the rightmost untrusted `X-Forwarded-For` hop) only when the connection itself
comes from a private address, which in the cluster means ingress-nginx. The *first* `X-Forwarded-For` entry is never used: anyone can
write it. Tests: `test/bacon8_web/client_ip_test.exs`.

## What else there would be (not wanted)

| | What it takes | What it gives, and costs |
|---|---|---|
| **Leave it** | Nothing | As above |
| **A small proxy on Windows** in front of Docker | nginx or HAProxy as a Windows service on ports 80 and 443, passing each connection on with the PROXY protocol; ingress-nginx moved to other ports and told to read it. Not tried yet | Real addresses with nobody else involved. One more program that must be running |
| **A Cloudflare Tunnel** (`k3s/cloudflared/README.md`) | A free Cloudflare account and the domain's nameservers moved to it | Real addresses, the home address hidden, the router's ports closed, protection from floods. All traffic passes through, and is readable by, another company |

The files for the tunnel are ready and do nothing until its token secret exists (`scripts/deploy-prod.sh` checks).
