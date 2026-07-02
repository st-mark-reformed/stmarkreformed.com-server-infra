#!/usr/bin/env bash
set -uo pipefail
SERVICE="traefik_traefik"
HOST="www.stmarkreformed.com"
GRACE=120     # let ingress come up on its own (raise if a healthy boot needs longer)
CONFIRM=90    # wait-and-verify after a forced heal
POLL=5

log(){ echo "[ingress-heal] $*"; }

# Healthy if the public HTTPS ingress answers. A 502 still counts: it means
# the port is published and Traefik is up — only the backend is warming.
ingress_ok(){
  curl -sk -o /dev/null -m 3 "https://localhost" -H "Host: $HOST" 2>/dev/null && return 0
  ss -ltn 'sport = :443' 2>/dev/null | grep -q LISTEN
}

# Wait up to 300s (60 * POLL) for swarm to report active on a cold boot.
for ((i=0;i<60;i++)); do docker info 2>/dev/null | grep -q 'Swarm: active' && break; sleep "$POLL"; done
# Swarm not up yet is expected this early — exit clean and let the next timer tick retry.
docker info 2>/dev/null | grep -q 'Swarm: active' || { log "swarm not active yet; will retry next tick"; exit 0; }
docker service inspect "$SERVICE" >/dev/null 2>&1 || { log "$SERVICE missing; abort"; exit 1; }

for ((t=0;t<GRACE;t+=POLL)); do ingress_ok && { log "ingress healthy; nothing to do"; exit 0; }; sleep "$POLL"; done

log "ingress down after ${GRACE}s; forcing $SERVICE"
docker service update --force "$SERVICE" >/dev/null 2>&1 || true
for ((t=0;t<CONFIRM;t+=POLL)); do ingress_ok && { log "restored after force"; exit 0; }; sleep "$POLL"; done

log "still down after force; restarting docker"
systemctl restart docker; sleep 30
ingress_ok && { log "restored after docker restart"; exit 0; }
log "FAILED to restore ingress"; exit 1
