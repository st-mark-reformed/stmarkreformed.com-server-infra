# certbot

TLS certificate issuance and renewal for the swarm host, via the **dockerized
`certbot/certbot` image** (webroot / HTTP-01). Traefik does **not** do ACME — it
serves certs from files (see `../traefik/`), and this component keeps those files
fresh.

## How it works

- `renew.sh` — runs `certbot renew` in a container against
  `/root/certbot/etc/letsencrypt`; pings a Cronitor heartbeat on success. Daily
  at 07:00 via `/etc/cron.d/swarm-infra-certbot`.
- `copy-certs.sh` — copies the renewed `live/*` fullchain+privkey into
  `/root/certbot/copied-certs/<domain>.cert|.key`, which the Traefik stack
  bind-mounts as `/certs` and hot-reloads. Daily at 22:00 via the same cron.
- The Cronitor URL is not committed; it is injected at deploy time into
  `/etc/swarm-infra/cronitor.env` from a GitHub Actions secret and sourced by
  `renew.sh` (shared with the disk-space monitor). Missing file → ping skipped,
  renewal still runs.

`install.sh` places the scripts and cron, and ensures the `/root/certbot/{etc,var,
copied-certs}` directory tree exists. It does **not** issue certs.

## Certs are runtime state, not code

`etc/letsencrypt/**` (certs, archive, LE account keys) and `copied-certs/**` are
**not** in this repo — a rebuilt box re-issues them. Domains/key types:
`www` + apex `stmarkreformed.com` (RSA); `api`, `auth` (ECDSA).

## Rebuild: restore, don't re-issue

`install.sh` deliberately does not issue certs. On a rebuild the normal path is to
**restore `/root/certbot/` from the automated Ivy backup** — certs (incl.
`copied-certs/`) come back in place and Traefik serves them once the stack is up.
Fresh `certbot certonly` issuance is only a fallback (no backup / new domain) and
depends on the app-stack HTTP-01 challenge path. Both procedures live in the
top-level [`RUNBOOK.md`](../RUNBOOK.md).
