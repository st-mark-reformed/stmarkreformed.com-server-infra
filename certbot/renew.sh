#!/usr/bin/env bash
#
# Renew all Let's Encrypt certs via the dockerized certbot (webroot). Run daily
# from /etc/cron.d/swarm-infra-certbot. copy-certs.sh (separate cron) then copies
# the renewed live certs into the directory Traefik mounts as /certs.

set -e

# Cronitor heartbeat URL is injected out-of-band: the deploy writes it from a
# GitHub Actions secret into /etc/swarm-infra/cronitor.env. A missing file (e.g.
# secret not set yet) just skips the ping — it must never block renewal.
CRONITOR_URL=
# shellcheck source=/dev/null
[ -f /etc/swarm-infra/cronitor.env ] && . /etc/swarm-infra/cronitor.env

/usr/bin/docker run --rm \
  -v "/root/certbot/var/www/letsencrypt:/var/www/letsencrypt" \
  -v "/root/certbot/etc/letsencrypt:/etc/letsencrypt" \
  -v "/root/certbot/var/log:/var/log" \
  certbot/certbot renew --no-random-sleep-on-renew

if [ -n "$CRONITOR_URL" ]; then
  curl "$CRONITOR_URL/2w0CuP"
fi
