# RUNBOOK — manual steps

`install.sh` and the deploy pipeline codify everything the host can *re-assert on
its own*. A short list of steps must be done **by hand** on a rebuild, because they
either precede the pipeline (the box isn't reachable yet) or must not be automated
(secret-bearing, or dependent on external state like DNS/backups). This is that
list.

## Prerequisite — GitHub secret

Create once (repo-scoped), referenced by the deploy workflow; never committed:

- **`CRONITOR_TELEMETRY_URL`** (secret) =
  `https://cronitor.link/p/<account-token>` — the base Cronitor URL that
  `certbot/renew.sh` and `maintenance/disk-space.sh` append their monitor paths
  to. The deploy writes it to `/etc/swarm-infra/cronitor.env` (mode 600). Until
  it's set, deploys still succeed and both scripts simply skip their pings.

## On a server rebuild (ordered)

### 1. Install + enroll Tailscale (before anything else can reach the box)

The deploy pipeline reaches the box over the tailnet, so the box must be on the
tailnet first — and the Hetzner firewall blocks public `:22`, so do this from the
**Hetzner Cloud console** (web VNC) on the fresh box:

```bash
curl -fsSL https://tailscale.com/install.sh | sh   # adds the repo + installs
tailscale up                                        # interactive browser auth
```

### 2. Restore certs from backup (primary path)

The whole `/root/certbot/` tree — the Let's Encrypt state (`etc/letsencrypt/`:
`live/ archive/ renewal/ accounts/`) **and** the Traefik-facing `copied-certs/` —
is backed up automatically to a volume on **Ivy** (the self-hosted runner). A
restore is the normal recovery: no Let's Encrypt round-trip, no DNS timing, no
dependency on the app-stack challenge path.

From Ivy (it already reaches the box over the tailnet as root), restore the tree
onto the box:

```bash
# on Ivy — set <backup-path> to the certbot backup dir on the Ivy volume
rsync -a <backup-path>/certbot/ root@100.82.195.58:/root/certbot/
```

Then deploy this repo to the new server which runs `install.sh`
(Traefik stack, cron, scripts, dirs). Because `copied-certs/` came back with the
restore, Traefik serves the certs the moment the stack is up — nothing else to
do.

> `install.sh` runs `docker stack deploy`, so Docker + an initialized swarm must
> already exist first (base provisioning — Pass 2, not yet codified).
