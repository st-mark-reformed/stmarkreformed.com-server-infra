#!/usr/bin/env bash
# Force-restarts swarm services whose container is running without a network.
# Pass --check to only report them (read-only; exits 1 if any are found).
set -uo pipefail
RECHECK=60           # a container must still be broken after this long to be healed
UPDATE_TIMEOUT=240   # how long to wait for one service to converge after a force

log(){ echo "[service-heal] $*"; }

# Prints "<container id> <service name>" for each running swarm container with
# an attached network that has no endpoint. Fails if docker can't list them.
broken_containers(){
  local ids
  ids="$(docker ps -q --no-trunc --filter label=com.docker.swarm.service.name)" || return 1
  [[ -n "$ids" ]] || return 0
  # A container can exit between ps and inspect; inspect still prints the rest.
  # shellcheck disable=SC2086  # ids are hex, one argument each
  docker inspect --format '{{.Id}} {{index .Config.Labels "com.docker.swarm.service.name"}}{{range .NetworkSettings.Networks}}{{if not .EndpointID}} MISSING{{end}}{{end}}' $ids 2>/dev/null \
    | awk '/ MISSING/ { print $1, $2 }'
  return 0
}

# Healthy once the service has a running container and none are broken.
service_ok(){
  local broken
  [[ -n "$(docker ps -q --filter "label=com.docker.swarm.service.name=$1")" ]] || return 1
  broken="$(broken_containers)" || return 1
  ! awk '{ print $2 }' <<<"$broken" | grep -Fx -- "$1" >/dev/null
}

# Swarm not up yet is expected early in a boot; the next timer tick retries.
[[ "$(docker info --format '{{.Swarm.LocalNodeState}}' 2>/dev/null)" == "active" ]] || { log "swarm not active yet; will retry next tick"; exit 0; }

first="$(broken_containers)" || { log "could not list containers"; exit 1; }
[[ -n "$first" ]] || { log "all containers networked; nothing to do"; exit 0; }

if [[ "${1:-}" == "--check" ]]; then
  log "containers without a network:"
  echo "$first"
  exit 1
fi

# Containers briefly lack endpoints while starting or stopping, so only act on
# the same container still being broken after a wait.
log "containers without a network, rechecking in ${RECHECK}s: $(awk '{ print $2 }' <<<"$first" | xargs)"
sleep "$RECHECK"
second="$(broken_containers)" || { log "could not list containers"; exit 1; }
services="$(grep -Fx -f <(echo "$first") <<<"$second" | awk '{ print $2 }' | sort -u)"
[[ -n "$services" ]] || { log "recovered on its own; nothing to do"; exit 0; }

failed=0
for service in $services; do
  log "$service has no network; forcing it"
  timeout "$UPDATE_TIMEOUT" docker service update --force --detach=false "$service" >/dev/null 2>&1 </dev/null \
    || log "$service update did not converge within ${UPDATE_TIMEOUT}s or failed"
  if service_ok "$service"; then
    log "$service restored"
    continue
  fi
  log "FAILED to restore $service"
  failed=1
done
exit "$failed"
