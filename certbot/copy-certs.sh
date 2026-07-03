#!/usr/bin/env bash
#
# Copy the current live certs into /root/certbot/copied-certs, which the Traefik
# stack bind-mounts read-as /certs and hot-reloads via its file provider. Run
# daily from /etc/cron.d/swarm-infra-certbot, after renew.sh. `-L` dereferences
# certbot's live/ symlinks so Traefik gets real files, not dangling links.

cp -L /root/certbot/etc/letsencrypt/live/www.stmarkreformed.com/fullchain.pem /root/certbot/copied-certs/www.stmarkreformed.com.cert
cp -L /root/certbot/etc/letsencrypt/live/www.stmarkreformed.com/privkey.pem /root/certbot/copied-certs/www.stmarkreformed.com.key

cp -L /root/certbot/etc/letsencrypt/live/api.stmarkreformed.com/fullchain.pem /root/certbot/copied-certs/api.stmarkreformed.com.cert
cp -L /root/certbot/etc/letsencrypt/live/api.stmarkreformed.com/privkey.pem /root/certbot/copied-certs/api.stmarkreformed.com.key

cp -L /root/certbot/etc/letsencrypt/live/auth.stmarkreformed.com/fullchain.pem /root/certbot/copied-certs/auth.stmarkreformed.com.cert
cp -L /root/certbot/etc/letsencrypt/live/auth.stmarkreformed.com/privkey.pem /root/certbot/copied-certs/auth.stmarkreformed.com.key
