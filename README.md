# swarm-infra

Host-level infrastructure for the St. Mark Reformed Docker Swarm node
(single-node swarm on Hetzner). This is **provisioning**, not application
code — it lives outside the app repo so a server rebuild or migration
can't silently drop it.

Install on a fresh (or existing) box:

```bash
sudo ./install.sh
```

`install.sh` is idempotent — running it again just re-asserts the same
state, so it's safe to call from the app deploy script as a safety net.

---

## ingress-heal

Self-healing for Docker Swarm ingress **port publication** after a reboot.

### Why this exists

After a reboot, swarm reliably restarts every *service* (the scheduler
state survives), but it does **not** reliably rebuild the *ingress routing
mesh* — the ingress overlay, the `ingress_sbox` namespace, and the
`DOCKER-INGRESS` NAT rules that actually bind :80/:443 on the host and
DNAT into the service. A single-node swarm is the worst case: there's no
second node holding live mesh state, so on every boot dockerd reconstructs
the whole ingress plumbing from disk. When that reconstruction races
container start, the task comes up **healthy but with its published port
never wired**.

That's exactly what happened: Traefik showed `Up ... (healthy)` in
`docker ps` but its PORTS column was **empty**, nothing was listening on
:443, and Cloudflare-less external monitoring saw a **Connection Timeout**
(packets dropped at a host with no socket to receive them — not a refusal,
not a firewall). `docker ps` "healthy" lied; the fix was:

```bash
docker service update --force traefik_traefik
```

which re-runs port publication *after* the mesh is up.

The likely *trigger* for losing the boot-time race that particular night
was an unclean dockerd teardown — Elasticsearch is slow to stop and can
get SIGKILLed past the stop timeout, leaving stale ingress state for the
next boot. "Never happened before" just meant we'd been winning the race
on every prior boot.

### What the heal does

A systemd timer fires **30s after every boot** (any cause: scheduled cron
reboot, power loss, hardware fault) and **every 3 min** thereafter as a
standing watchdog. Each run:

1. Waits up to 300s for swarm to report active (clean no-op exit if not —
   the next tick retries).
2. Probes the **real public ingress**: `curl https://localhost` with the
   prod Host header. A 502 counts as healthy (port published, backend
   warming). This deliberately does **not** trust `docker ps` "healthy"
   or a raw socket — both can mislead.
3. If ingress is down for the full grace window, escalates:
   `docker service update --force traefik_traefik` → re-check →
   `systemctl restart docker` as last resort, verifying after each step.

When healthy, a run exits in well under a second, so the periodic checks
are nearly free.

### Customizing

The two knobs that are deployment-specific live at the top of
`ingress-heal/swarm-ingress-heal.sh`:

- `SERVICE` — the swarm service that publishes :80/:443 (`traefik_traefik`)
- `HOST` — a vhost Traefik serves, used only as the health-probe Host header

### Verifying

```bash
# one-shot run on a healthy box — want "ingress healthy; nothing to do"
sudo systemctl start swarm-ingress-heal.service
journalctl -u swarm-ingress-heal.service -n 5 --no-pager

# after a real reboot — shows which path it took
journalctl -u swarm-ingress-heal.service -b
```

---

## Open infra TODOs

Host state still living only on the box, queued to be folded in via the same
deploy pipeline. Full breakdown, sequencing, and open decisions:
[`ai-project-architecture-guidance/Plans/fold-in-host-infra.md`](ai-project-architecture-guidance/Plans/fold-in-host-infra.md).

**Codify (this repo):**

- **Traefik ingress stack** (`/root/swarm/traefik/`) — compose + file-provider
  TLS config; Traefik terminates TLS from files, not ACME.
- **certbot TLS** (`/root/certbot/`) — dockerized certbot (webroot) `renew.sh` +
  `copy-certs.sh` that feed Traefik's `/certs`; scripts + issuance runbook only,
  never the cert/account key material.
- **Cron** — weekly reboot (the reason `ingress-heal` exists), certbot
  renew/copy, weekly `docker system prune`, disk-space monitor. Likely as
  per-component `/etc/cron.d` drop-ins.
- **Base provisioning** — docker + compose plugin, `docker swarm init`,
  tailscale, git, htop.
- **Host scripts** — `/root/scripts/disk-space.sh` (disk-usage Cronitor heartbeat).
- **Decouple the cert HTTP-01 challenge from the app stack** *(deferred)* — the
  webroot `/.well-known/acme-challenge` path is currently served by the **app
  stack**, so cert issuance/renewal is coupled to app deploys and a from-scratch
  TLS bootstrap isn't self-contained. Move/codify that serving path (cross-repo)
  so ingress TLS stands on its own.

**Hardening (deliberate track):**

- **SSH** — `/etc/ssh/sshd_config.d/` is empty, so password auth is at the
  Ubuntu default (enabled); add a drop-in (`PasswordAuthentication no`,
  `PermitRootLogin prohibit-password`) and gate public `:22` behind Tailscale.
- **MySQL `0.0.0.0:3306`** — the publish is in the **app repo** (`smrc_db`), so
  the bind-to-overlay fix is cross-repo, not here.
- Hetzner cloud firewall rules are external (document, not codified).

---
