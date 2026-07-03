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

### 1. Enroll Tailscale (before anything else can reach the box)

The deploy pipeline reaches the box over the tailnet, so the box must be on the
tailnet first. On the fresh box (Hetzner console or public `ssh`, while `:22` is
still open):

```bash
tailscale up
```

Authenticate interactively in the browser. No stored key/secret. Confirm the
tailnet IP matches `vars.PROD_DEPLOY_SSH_HOST` (currently `100.82.195.58`).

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

Then run `install.sh` (Traefik stack, cron, scripts, dirs). Because
`copied-certs/` came back with the restore, Traefik serves the certs the moment
the stack is up — nothing else to do. (If a backup ever held only
`etc/letsencrypt/`, run `/root/certbot/copy-certs.sh` once to repopulate
`copied-certs/`.)

> `install.sh` runs `docker stack deploy`, so Docker + an initialized swarm must
> already exist first (base provisioning — Pass 2, not yet codified).

### 2b. Fallback — issue fresh (no backup, or a brand-new domain)

Only when there's no usable backup. Issues against Let's Encrypt via the
dockerized certbot (webroot / HTTP-01).

> ⚠️ **Challenge-serving path is not in this repo.** HTTP-01 webroot validation
> needs `http://<domain>/.well-known/acme-challenge/` to serve files under
> `/root/certbot/var/www/letsencrypt`. That path is served by the **app stack**
> (confirmed) — it must be up first, or issuance fails. Tracked as a deferred
> decoupling TODO (README / plan).

DNS for each domain must resolve to the box and `:80` be reachable. Key types
match the live renewal configs:

```bash
# www + apex (RSA)
docker run --rm \
  -v "/root/certbot/var/www/letsencrypt:/var/www/letsencrypt" \
  -v "/root/certbot/etc/letsencrypt:/etc/letsencrypt" \
  certbot/certbot certonly --webroot -w /var/www/letsencrypt \
  --key-type rsa -d www.stmarkreformed.com -d stmarkreformed.com

# api (ECDSA)
docker run --rm \
  -v "/root/certbot/var/www/letsencrypt:/var/www/letsencrypt" \
  -v "/root/certbot/etc/letsencrypt:/etc/letsencrypt" \
  certbot/certbot certonly --webroot -w /var/www/letsencrypt \
  --key-type ecdsa -d api.stmarkreformed.com

# auth (ECDSA)
docker run --rm \
  -v "/root/certbot/var/www/letsencrypt:/var/www/letsencrypt" \
  -v "/root/certbot/etc/letsencrypt:/etc/letsencrypt" \
  certbot/certbot certonly --webroot -w /var/www/letsencrypt \
  --key-type ecdsa -d auth.stmarkreformed.com
```

Then publish to Traefik and (re)deploy ingress:

```bash
/root/certbot/copy-certs.sh
docker stack deploy --compose-file /root/swarm/traefik/docker-compose.traefik.yml --prune traefik
```
