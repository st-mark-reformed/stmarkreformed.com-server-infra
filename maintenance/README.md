# maintenance

Host maintenance jobs, shipped as a single `/etc/cron.d/swarm-infra-maintenance`
drop-in plus the disk monitor script. `install.sh` places the script at
`/root/scripts/disk-space.sh` and the cron file in `/etc/cron.d/`.

## Files

- `disk-space.sh` → `/root/scripts/disk-space.sh`. Every 5 minutes: checks `/` usage
  against a 90% threshold and heartbeats Cronitor (healthy, or `?state=fail` when
  over). Reads the Cronitor base URL from `/etc/swarm-infra/cronitor.env` (injected at
  deploy from an Actions secret; shared with [`certbot`](../certbot)). No URL → it
  exits quietly.
- `swarm-infra-maintenance.cron` → `/etc/cron.d/swarm-infra-maintenance`:
  - **Sun 03:00** — weekly reboot. [`ingress-heal`](../ingress-heal) re-publishes
    ingress after the boot, and [`service-heal`](../service-heal) restarts services
    that came up without a network.
  - **`*/5`** — disk-space monitor.
  - **Sun 01:00** — `docker system prune --all --force`.

## Note

These jobs previously lived in the hand-edited **root crontab**; the one-time cutover
(removing the old crontab lines) is done manually — the `/etc/cron.d/` drop-in is now
the sole source of truth.
