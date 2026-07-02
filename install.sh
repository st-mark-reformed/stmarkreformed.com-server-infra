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

# --- ingress heal: self-healing for swarm ingress port publication ---
install -m 0755 "$HEAL/swarm-ingress-heal.sh"      /usr/local/bin/swarm-ingress-heal.sh
install -m 0644 "$HEAL/swarm-ingress-heal.service" /etc/systemd/system/swarm-ingress-heal.service
install -m 0644 "$HEAL/swarm-ingress-heal.timer"   /etc/systemd/system/swarm-ingress-heal.timer

systemctl daemon-reload
systemctl enable --now swarm-ingress-heal.timer

echo
echo "Installed. Timer:"
systemctl list-timers swarm-ingress-heal.timer --no-pager || true
