# traefik

The swarm **ingress stack** — the service that publishes :80/:443 on the host and
routes to every app service. Deployed as its own `traefik` stack, separate from the
`smrc` app stack. `install.sh` writes these files to `/root/swarm/traefik/`, ensures
the `traefik` overlay network, and runs `docker stack deploy`.

## Files

- `docker-compose.traefik.yml` — the stack: `traefik:2.11.24` +
  `tecnativa/docker-socket-proxy:0.1`. Publishes :80/:443 host-mode; pins Traefik to
  the manager node.
- `docker-traefik-conf.yml` — Traefik's file-provider dynamic config: TLS options
  (min 1.2, `sniStrict`, explicit cipher suites) and the list of cert files.
- `run.sh` — manual deploy helper (create overlay net + `docker stack deploy`);
  `install.sh` performs the same steps idempotently.
- `list.sh` — convenience: node/task placement across the swarm.

## Key facts

- **TLS is terminated from files, not ACME.** Traefik loads certs from `/certs`
  (bind-mounted from `/root/certbot/copied-certs`), kept fresh by the [`certbot`](../certbot)
  component. Traefik hot-reloads on file change.
- Traefik reaches the Docker API only through the **socket-proxy** (least-privilege;
  no direct socket mount on Traefik itself).
- The dashboard router is **HTTP-only** on
  `traefik.smrc-hetzner-docker.buzzingpixel.com` (the `websecure` block is commented
  out) — a later hardening candidate.
- After a reboot, ingress port publication can fail to wire; [`ingress-heal`](../ingress-heal)
  is the standing safety net for exactly this stack.
