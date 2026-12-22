# swarm-infra

Host-level infrastructure for the St. Mark Reformed Docker Swarm node
(single-node swarm on Hetzner). This is **provisioning**, not application
code — it lives outside the app repo so a server rebuild or migration
can't silently drop it. Everything here is **idempotent, re-assertable
state**: `install.sh` declares what the host should be and is safe to run
repeatedly.

## What's here

Each component is a subdirectory with its own README:

- **[`ingress-heal/`](ingress-heal/README.md)** — systemd timer that re-publishes
  Traefik's swarm ingress ports after a reboot (they don't reliably rewire on boot).
  This is the incident that started the repo.
- **[`service-heal/`](service-heal/README.md)** — systemd timer that restarts any
  swarm service whose container came up without a network after a reboot.
- **[`traefik/`](traefik/README.md)** — the ingress stack: Traefik (TLS terminated
  from files) + a least-privilege Docker socket-proxy. Publishes :80/:443.
- **[`certbot/`](certbot/README.md)** — dockerized Let's Encrypt renew + copy that
  keep Traefik's certs fresh; scripts only, never key material.
- **[`maintenance/`](maintenance/README.md)** — disk-space monitor and host cron
  (weekly reboot, weekly `docker system prune`).

Top-level: **`install.sh`** (the idempotent installer that asserts all of the
above), **[`RUNBOOK.md`](RUNBOOK.md)** (the few manual, pre-pipeline rebuild steps),
and **`.github/workflows/deploy.yml`** (CI).

## Install & deploy

```bash
bash install.sh          # as root
```

`install.sh` is idempotent — re-running just re-asserts the same state, so it's also
called from the app deploy as a safety net. Delivery is automated: **push to `main`**
→ the `validate` job (`bash -n` + shellcheck) gates the `deploy` job, which runs on
the self-hosted **Ivy** runner (on the tailnet), rsyncs the repo to
`/opt/swarm-infra`, runs `install.sh`, and verifies ingress. Design/rationale:
[`ai-project-architecture-guidance/Plans/github-actions-deploy.md`](ai-project-architecture-guidance/Plans/github-actions-deploy.md).

## Rebuilding the box

A handful of steps must be done by hand — they precede the pipeline (the box isn't
on the tailnet yet) or must not be automated (cert restore, secrets). They live in
**[`RUNBOOK.md`](RUNBOOK.md)**.

---

## Open infra TODOs

Full breakdown, sequencing, and resolved decisions:
[`ai-project-architecture-guidance/Plans/fold-in-host-infra.md`](ai-project-architecture-guidance/Plans/fold-in-host-infra.md).

**Shipped (Pass 1, 2026-07-03):** `traefik/` ingress stack, `certbot/` TLS
renew/copy, `maintenance/` (disk monitor) + `/etc/cron.d` drop-ins — all codified
and deploying via the pipeline.

**Remaining to codify:**

- **Base provisioning** (`bootstrap/`) — docker + compose plugin, `docker swarm
  init`, git, htop. (Tailscale is *not* codified — its install + enroll are a
  manual pre-pipeline step; see `RUNBOOK.md`.)
- **SSH: disable password auth** — `/etc/ssh/sshd_config.d/` is empty, so password
  auth is at the Ubuntu default (enabled). Ship a drop-in
  (`PasswordAuthentication no`, `PermitRootLogin prohibit-password`) for key-only
  defense-in-depth. sshd is already unreachable from the public internet (see
  below), so this is hygiene, not a hole.

**Deferred / out of scope:**

- **Decouple the cert HTTP-01 challenge from the app stack** — the webroot
  `/.well-known/acme-challenge` path is served by the **app stack**, coupling cert
  issuance/renewal to app deploys. Cross-repo; renewals work today, so not urgent.
- **MySQL `0.0.0.0:3306`** — the publish is in the **app repo** (`smrc_db`) and is
  firewall-shielded (below); bind-to-overlay is nice-to-have defense-in-depth.

**Perimeter (already locked, external — Hetzner cloud firewall):** inbound
`:80/:443` only (so `:22` and `:3306` are not publicly reachable); egress
`:80/:443/:993/:587`. Not codifiable in-repo beyond this note.

---
