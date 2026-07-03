#!/usr/bin/env bash
#
# Manual/standalone deploy of the Traefik ingress stack. `install.sh` performs
# the same two steps as part of the idempotent host install; this is kept for
# hand-running from /root/swarm/traefik on the box.

docker network create --driver overlay --scope swarm traefik || true
docker stack deploy --compose-file docker-compose.traefik.yml --prune traefik
