#!/bin/sh
#
# Monitor root-filesystem usage and heartbeat to Cronitor every 5 minutes
# (from /etc/cron.d/swarm-infra-maintenance). Reports "fail" over the threshold.

ALERT=90 # percent-used alert threshold

# Cronitor ping URL is injected out-of-band: the deploy writes it from a GitHub
# Actions secret into /etc/swarm-infra/cronitor.env (shared with certbot renew).
# No URL (e.g. secret not set) → nothing to report to, so exit quietly.
CRONITOR_URL=
# shellcheck source=/dev/null
[ -f /etc/swarm-infra/cronitor.env ] && . /etc/swarm-infra/cronitor.env
[ -n "$CRONITOR_URL" ] || exit 0

df -H / | grep -vE '^Filesystem|tmpfs|cdrom' | awk '{ print $5 " " $1 }' | while read -r output; do
    usep=$(echo "$output" | awk '{ print $1 }' | cut -d'%' -f1)
    if [ "$usep" -le "$ALERT" ]; then
        curl "$CRONITOR_URL/ei7pc9"
    else
        curl "$CRONITOR_URL/ei7pc9?state=fail"
    fi
done
