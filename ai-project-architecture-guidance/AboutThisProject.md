# CLAUDE.md — swarm-infra

Project context for Claude Code. Read `ingress-heal/README.md` for the full
ingress incident write-up and `README.md` for the component index; this file
is the operating brief.

## What this repo is

Host-level **infrastructure / provisioning** for the single-node Docker
Swarm host on Hetzner (`smrc-hetzner-docker`). It is **not** application
code — the apps live in their own repos and ship as private images at
`ghcr.io/st-mark-reformed/*`.

The purpose: anything the *host* needs in order to be correct must live
here as code, so a server rebuild or migration can't silently drop it.
Heuristic — if you're about to hand the user a manual "run this on the
box" step, the real deliverable is usually to **codify it here** instead.

Components so far: `ingress-heal/`, `traefik/`, `certbot/`, `maintenance/`
(Pass 1 shipped). Base provisioning and an sshd hardening drop-in remain
(see README TODOs).

## Golden rules

- **Installers are idempotent.** `install.sh` declares desired state and
  is safe to run repeatedly — it's run both at provision time and from the
  app deploy as a safety net. Preserve that property in anything you add.
- **Repo == server; no drift.** `install.sh` overwrites files in place,
  so whatever a script says *here* becomes the server's reality on the
  next run. Never commit a script that doesn't match the intended running
  state.
- **Syntax-check before declaring done:** `bash -n <script>` on any shell
  script; `shellcheck` if available.

## Environment (not visible from the repo)

- Single-node Docker **Swarm** on Hetzner. Ingress is **Traefik** (swarm
  service `traefik_traefik`), publishing :80/:443 through the swarm
  routing mesh.
- Stack (approx): traefik + traefik-socket-proxy; web / auth / api
  (+ api schedule-runner, queue-consumer); elasticsearch 7.14;
  valkey (redis); mysql (`smrc_db`).
- **Hetzner cloud firewall** allows only inbound 80 / 443 (SSH :22 is **not**
  public — reach the box over Tailscale only); egress is limited to
  80 / 443 / 993 / 587. **Tailscale** runs on the host (CGNAT `100.64.0.0/10`).
  Images are **private** on ghcr.io.
- Local dev machine is macOS, fish shell; user edits with vi on the server;
  server access is as root. You are never to try to connect to the server.

## Security posture (matters here)

- The host had a prior compromise (React2Shell RCE → ClickFix injection)
  on a *different* app. Treat security as first-class.
- **Known open risk:** `smrc_db` publishes `0.0.0.0:3306` — only the
  Hetzner firewall stands between MySQL and the internet. Bind to
  overlay/loopback (tracked in README TODOs).
- SSH (:22) is already gated — the Hetzner FW blocks it publicly, so SSH is
  Tailscale-only. Remaining SSH hardening: disable password auth via an
  `/etc/ssh/sshd_config.d/` drop-in (root-only, key-based). Don't widen the
  attack surface.
- Never hardcode secrets or commit keys. The human creates any credentials
  in GitHub / on the host; the workflow references secrets by name only.

## Component: ingress-heal

Self-heals Docker Swarm **ingress port publication** after a reboot.
Short version (full story in README):

- After a reboot, swarm restarts services but doesn't reliably rebuild the
  ingress mesh → Traefik comes up "healthy" with **no published port**,
  nothing on :443, external monitors see a **connection timeout**.
- Proven fix: `docker service update --force traefik_traefik`.
- The heal is a systemd timer (30s after every boot, then every 3 min)
  that probes the **real public ingress** (`curl https://localhost` with
  the prod Host header; a 502 counts as up) and escalates:
  force-update Traefik → `systemctl restart docker` (disruptive; last
  resort), verifying at each step.
- The detector deliberately does **not** trust `docker ps` "healthy" or a
  raw listening socket — both misled during the incident. Do not
  "simplify" it back to those.
- Verify: `sudo systemctl start swarm-ingress-heal.service` should log
  `ingress healthy; nothing to do`; after a real reboot,
  `journalctl -u swarm-ingress-heal.service -b`.

## Working with this user

- Senior Staff-level engineer — be direct, minimal caveats, no hand-holding or
  repeated warnings.
- Phase-based planning over detailed implementation prescriptions when
  scoping new work.
- When a fix would otherwise be a manual server step, propose codifying it
  in this repo.
