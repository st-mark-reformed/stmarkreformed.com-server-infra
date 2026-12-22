# service-heal

Restarts swarm services whose container is **running without a network**.

## Why this exists

After the weekly reboot on 2026-12-20, Docker hit an error while starting the
Elasticsearch container (`task must be stopped before deletion: running`). The
process survived, but Docker had torn down its network. Swarm still reported the
service as `1/1` and "Running", so nothing restarted it, and message search was
down for about 47 hours. The fix was:

```bash
docker service update --force smrc_elasticsearch
```

[`ingress-heal`](../ingress-heal) doesn't catch this: it only probes Traefik.
Any service could hit the same error at boot, so this component checks them all.

## What the heal does

A systemd timer fires **60s after every boot** and about **every 3 min**
thereafter. Each run:

1. Exits cleanly if swarm isn't active yet; the next tick retries.
2. Looks for running swarm containers attached to a network with an empty
   `EndpointID`, which is how the broken container looked in `docker inspect`.
3. Waits 60s and looks again. Containers can briefly look like this while
   starting or stopping, so only the same container still broken is acted on.
4. Runs `docker service update --force` on each affected service, then checks
   that it has a running container with a network.

It only restarts affected services, never Docker itself. A failed heal exits
non-zero, and the next tick tries again.

It does **not** detect an app that has a network but has stopped answering.
That's the job of a healthcheck in the app repo's compose file.

## Verifying

```bash
# read-only: report broken containers without restarting anything
sudo /usr/local/bin/swarm-service-heal.sh --check

# one-shot run on a healthy box: want "all containers networked; nothing to do"
sudo systemctl start swarm-service-heal.service
journalctl -u swarm-service-heal.service -n 5 --no-pager
```
