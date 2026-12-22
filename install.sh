#!/usr/bin/env bash
#
# Idempotent installer for host-level swarm infrastructure.
# Safe to run repeatedly: it declares desired state and re-asserts it.
# Run as root, e.g. from a fresh-box runbook or from the app deploy script.
#
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Must run as root: sudo $0" >&2
  exit 1
fi

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HEAL="$SRC_DIR/ingress-heal"
SERVICE_HEAL="$SRC_DIR/service-heal"

# --- ingress heal: self-healing for swarm ingress port publication ---
install -m 0755 "$HEAL/swarm-ingress-heal.sh"      /usr/local/bin/swarm-ingress-heal.sh
install -m 0644 "$HEAL/swarm-ingress-heal.service" /etc/systemd/system/swarm-ingress-heal.service
install -m 0644 "$HEAL/swarm-ingress-heal.timer"   /etc/systemd/system/swarm-ingress-heal.timer

# --- service heal: restarts services whose container lost its network at boot ---
install -m 0755 "$SERVICE_HEAL/swarm-service-heal.sh"      /usr/local/bin/swarm-service-heal.sh
install -m 0644 "$SERVICE_HEAL/swarm-service-heal.service" /etc/systemd/system/swarm-service-heal.service
install -m 0644 "$SERVICE_HEAL/swarm-service-heal.timer"   /etc/systemd/system/swarm-service-heal.timer

systemctl daemon-reload
systemctl enable --now swarm-ingress-heal.timer swarm-service-heal.timer

# Shared config dir for deploy-injected secrets (e.g. cronitor.env). The deploy
# writes the file contents from an Actions secret; this only ensures the dir, so
# a secret-less safety-net run never clobbers an injected value.
install -d -m 0755 /etc/swarm-infra

# --- traefik: swarm ingress stack (terminates TLS from files in /certs) ---
TRAEFIK="$SRC_DIR/traefik"
install -d -m 0755 /root/swarm/traefik
install -d -m 0755 /root/certbot/copied-certs   # traefik bind-mounts this as /certs
install -m 0644 "$TRAEFIK/docker-compose.traefik.yml" /root/swarm/traefik/docker-compose.traefik.yml
install -m 0644 "$TRAEFIK/docker-traefik-conf.yml"    /root/swarm/traefik/docker-traefik-conf.yml
install -m 0755 "$TRAEFIK/run.sh"                     /root/swarm/traefik/run.sh
install -m 0755 "$TRAEFIK/list.sh"                    /root/swarm/traefik/list.sh
docker network create --driver overlay --scope swarm traefik 2>/dev/null || true
docker stack deploy --compose-file /root/swarm/traefik/docker-compose.traefik.yml --prune traefik

# --- certbot: dockerized LE renewal + copy of certs into traefik's /certs ---
CERTBOT="$SRC_DIR/certbot"
install -d -m 0755 /root/certbot \
  /root/certbot/var/www/letsencrypt /root/certbot/etc/letsencrypt /root/certbot/var/log
install -m 0755 "$CERTBOT/renew.sh"                 /root/certbot/renew.sh
install -m 0755 "$CERTBOT/copy-certs.sh"            /root/certbot/copy-certs.sh
install -m 0644 "$CERTBOT/swarm-infra-certbot.cron" /etc/cron.d/swarm-infra-certbot

# --- maintenance: disk monitor, weekly reboot, weekly docker prune ---
MAINT="$SRC_DIR/maintenance"
install -d -m 0755 /root/scripts
install -m 0755 "$MAINT/disk-space.sh"                   /root/scripts/disk-space.sh
install -m 0644 "$MAINT/swarm-infra-maintenance.cron"    /etc/cron.d/swarm-infra-maintenance

echo
echo "Installed. Timers:"
systemctl list-timers swarm-ingress-heal.timer swarm-service-heal.timer --no-pager || true
echo
echo "Traefik stack:"
docker stack services traefik || true
