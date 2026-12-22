# Real visitor addresses

**The hub's half is in; the tunnel is not up**, so `/admin/security` shows Docker's own address for every visitor.

**Why the address was lost.** Docker Desktop forwards ports from Windows into its VM by proxying each
connection, so every visitor reaches ingress-nginx from `192.168.65.3`. No nginx or Kubernetes setting
can recover an address that never arrives. That one address can't be blocked or lock everyone out, by design.

**The fix has two halves.**

1. **In the hub**: `Bacon8Web.ClientIP` is the endpoint's first plug and the only code
   that reads forwarding headers (BACON8.md §6 invariant 19). It believes `X-Real-IP` (else the rightmost untrusted
   `X-Forwarded-For` hop) only when the connection itself comes from a private address, which in the
   cluster means ingress-nginx. The *first*
   `X-Forwarded-For` entry is never used: anyone can write it. Tests: `test/bacon8_web/client_ip_test.exs`.
2. **In front of the cluster** (the owner's steps, `k3s/cloudflared/README.md`): a Cloudflare Tunnel.
   Two `cloudflared` pods dial out to Cloudflare; visitors reach Cloudflare, which sends their address
   in `CF-Connecting-IP`; ingress-nginx believes it only from the pods' range (`proxy-real-ip-cidr`) and
   passes it on as `X-Real-IP`. `scripts/deploy-prod.sh` applies both once the tunnel's token secret
   exists. It also hides the home address, lets the router's 80/443 forwards be closed, and puts
   Cloudflare's DDoS protection and CSAM Scanning Tool in front (trust-and-safety.md).

Until the tunnel is up nothing changes on the page; afterwards new events show real addresses, which
the Block buttons and the automatic blocks accept. Older events keep `192.168.65.3`, as does anything
that still arrives through an open port forward (it can't be blocked, by design). Per-address limits
(registration, the API, `auth_login`) become per-visitor again at the same moment.
