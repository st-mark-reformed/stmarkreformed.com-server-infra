# Plan: Deploy swarm-ingress-heal as versioned infrastructure

> **Status: ✅ Shipped (2026-07-02).** All four phases complete; the pipeline
> is live and proven end-to-end (push to `main` → validate → deploy on `Ivy`
> → rsync → `install.sh` → verify `ingress healthy; nothing to do`, timer
> active). This document is retained as the **as-built record** and the
> template for folding in future components. Deltas between the original plan
> and what actually shipped are called out inline and summarised under
> "As-built notes" at the end.

## Context

The ingress-heal fix (systemd timer that re-publishes Traefik's swarm
ingress ports after a reboot) currently exists **only because it was set up
by hand on the Hetzner box**. That violates the whole premise of this repo:
servers are ephemeral, and a rebuild must not silently drop host config.

The four ingress-heal files (`.sh`, `.service`, `.timer`, `README.md`) were
dropped at the repo root as a staging step. The goal now is to (1) give them
their intended home and (2) make `install.sh` run automatically on the box
from CI, so this repo becomes the source of truth for host infra and a
rebuild is push-button. This is the first component; Traefik config and the
manual cron jobs get folded in later using the same deploy machinery.

Deploy model mirrors the existing app repo (`stmarkreformed.com`): GitHub
runners do any building, and **deployment runs on the self-hosted Mac-mini
runner `Ivy`** which is already on the Tailscale network and already holds
SSH access to the prod box. This repo builds nothing, so it's validate +
deploy only.

## Reference (established, working pattern)

`stmarkreformed.com/.github/workflows/ci.yml` — the `deploy` job
(`runs-on: Ivy`) is the template. It authenticates to the box with:
- `vars.PROD_DEPLOY_SSH_USER` (root)
- `vars.PROD_DEPLOY_SSH_HOST` (tailnet address of the box)
- `secrets.PROD_DEPLOY_SSH_PRIVATE_KEY`

We reuse the **same** three settings (org-level, or add them to this repo).

---

## Phase 1 — Repo reorg (make reality match the code) — ✅ done

`install.sh:15` already sets `HEAL="$SRC_DIR/ingress-heal"` and `README.md`
already documents `ingress-heal/…` paths. The files are just in the wrong
place. Move them into a subdirectory; no content changes to the scripts.

The infra files (`install.sh`, `README.md`, `CLAUDE.md`,
`swarm-ingress-heal.*`) are still **untracked** — the initial commit only
added config scaffolding. So this is a plain `mv` into place followed by the
first `git add`, not a `git mv`.

- Create `ingress-heal/` and move into it:
  - `swarm-ingress-heal.sh`
  - `swarm-ingress-heal.service`
  - `swarm-ingress-heal.timer`
- Keep at repo root: `install.sh`, `README.md`, `CLAUDE.md`,
  `ai-project-architecture-guidance/`.
- Component README: root `README.md` currently holds both the repo intro
  *and* the ingress-heal deep-dive. Recommendation: leave it at root as-is
  for now (single component); split into `ingress-heal/README.md` only when
  the second component lands.
- `.gitignore` already exists (in the initial commit); no changes needed.
  `.idea/` is intentionally tracked — PHPStorm keeps its own `.gitignore`
  inside `.idea/`, and the non-user project config there is committed on
  purpose. Do not add `.idea/` to the repo `.gitignore`.

**Drift check before first deploy (important):** `install.sh` overwrites
files on the box in place. Confirm the three files in `ingress-heal/` are
byte-for-byte what is *actually running* on the server today (they were
authored manually there). If the live box differs, reconcile the repo to the
box first — otherwise the first deploy silently changes running behavior.

## Phase 2 — CI validation job (gate before anything touches the box) — ✅ done

New workflow `.github/workflows/deploy.yml`, job `validate`,
`runs-on: ubuntu-latest`, triggered on `push` and `pull_request`:
- `actions/checkout@v4`
- `bash -n` on `install.sh` and `ingress-heal/*.sh`
- `shellcheck` on the same (honors the "syntax-check before done" golden
  rule).

## Phase 3 — Deploy job (on `Ivy`, rsync + install.sh) — ✅ done

Second job in the same workflow, `deploy`, `runs-on: Ivy`,
`needs: [validate]`, guarded `if: github.ref == 'refs/heads/main'`:

1. `actions/checkout@v4`.
2. Write `secrets.PROD_DEPLOY_SSH_PRIVATE_KEY` to a temp keyfile (chmod 600),
   passed via `env:` (not inline interpolation) to avoid script injection.
3. **Connectivity precheck** (`ssh … 'echo connected as …'`) as the first
   remote action, so a bad connection fails loudly and early.
4. **rsync** the repo to the box (no git creds on the box, and `--delete`
   enforces the repo==server no-drift rule):
   ```
   rsync -avz --delete --timeout=60 \
     --exclude '.git' --exclude '.idea' \
     -e "$SSH" \
     ./  "$DEPLOY_USER@$DEPLOY_HOST:/opt/swarm-infra/"
   ```
5. Run the idempotent installer over SSH — via `bash` because the file is
   tracked `644` (not `+x`); no `sudo` since the deploy user is root:
   ```
   ssh … 'bash /opt/swarm-infra/install.sh'
   ```
6. **Verify** (mirrors README "Verifying"): trigger a one-shot and assert the
   healthy no-op path, then confirm the timer is active:
   ```
   ssh … 'systemctl start swarm-ingress-heal.service && \
          journalctl -u swarm-ingress-heal.service -n 5 --no-pager && \
          systemctl is-active --quiet swarm-ingress-heal.timer'
   ```
   Fail the job if the timer isn't `active`.
7. Always remove the temp keyfile (cleanup step, `if: always()`).

**As-built `$SSH` options (important):**
`ssh -i <keyfile> -o StrictHostKeyChecking=accept-new -o IdentitiesOnly=yes
-o BatchMode=yes -o ConnectTimeout=15`. `BatchMode` + `ConnectTimeout` are
not optional — without them a transient tailnet/host-key snag hangs the job
silently for minutes instead of failing fast (this bit us on the first run).

Target dir `/opt/swarm-infra` (conventional for host infra; the app repo
uses `/root/stmarkreformed.com`, so we keep infra separate). Deploy user is
root, so it can write there and run `install.sh`.

Triggers: `push` to `main` is primary. Also include `workflow_dispatch` — it
adds no auto-deploy risk and gives a manual "re-assert state" button,
matching the app repo. The `validate` job runs on PRs too; `deploy` is gated
to `main` only.

## Phase 4 — Prerequisites & first deploy — ✅ done

Human/GitHub-side (the human creates credentials; the workflow only
references them by name):

- **Runner: registered repo-scoped** (a second runner instance on the Mac
  mini, label `Ivy`, runner group `Default`) — chosen over org-level to keep
  blast radius contained and avoid depending on runner-group scoping. Labels
  are per-runner, so `runs-on: Ivy` resolves without any workflow change.
- `PROD_DEPLOY_SSH_USER` (`root`), `PROD_DEPLOY_SSH_HOST`
  (`smrc-hetzner-docker`, tailnet IP `100.82.195.58`) as **repo-scoped
  variables**, and `PROD_DEPLOY_SSH_PRIVATE_KEY` as a **repo-scoped secret**.
  The deploy key was already authorised on the box (reused from the app repo).
- First run confirmed: `validate` → `deploy` green, verify step logged
  `[ingress-heal] ingress healthy; nothing to do` with the timer active.

## Files touched

- move + `git add` → `ingress-heal/swarm-ingress-heal.{sh,service,timer}`
  (files are currently untracked)
- first `git add` of `install.sh`, `README.md`, `CLAUDE.md`
- new `.github/workflows/deploy.yml` (jobs: `validate`, `deploy`)
- no changes to `install.sh` (path already correct) or the script logic
- no `.gitignore` changes (already committed; `.idea/` stays tracked)

## Verification (end-to-end)

1. ✅ Local: `bash -n` clean. (`shellcheck` ran in CI — zero findings.)
2. ✅ `validate` job green; gates `deploy`.
3. ✅ Push to `main`: full run green; verify showed
   `ingress healthy; nothing to do` and the timer active.
4. Idempotency: implicitly proven (the shipping run re-asserted over an
   already-installed box cleanly); any future push re-proves it for free.
5. ⏳ **Not yet exercised — real proof:** reboot the box and check
   `journalctl -u swarm-ingress-heal.service -b`. Do this in the next
   maintenance window to confirm the boot-time heal path fires.

## As-built notes (deltas from the original plan)

- **Runner ended up repo-scoped, not org-level** — see Phase 4.
- **`install.sh` invoked via `bash`, not `sudo ./`** — the file is tracked
  `644` and the deploy user is already root.
- **SSH hardening added after the first run hung 6 min:** `BatchMode=yes` +
  `ConnectTimeout=15`, plus a connectivity precheck and `rsync -avz
  --timeout=60`. Any future native-`ssh` step from the runner must keep
  these. The original hang was likely a transient tailnet/host-key warmup on
  the freshly-registered runner; the hardening makes such snags fail fast and
  legibly rather than silently.

## Adding the next component (reuse this pipeline)

New subdirectory under the repo root, extend the idempotent `install.sh` to
assert its desired state, push to `main`. No workflow changes needed. Queued
components: Traefik/SSL setup, the hand-set cron jobs (see "Out of scope" and
the README "Open infra TODOs").

## Out of scope (tracked, not now)

- Codifying the Traefik/SSL setup and the manual cron jobs (next components,
  same deploy path).
- Binding `smrc_db` off `0.0.0.0:3306`; taking public `:22` off the Hetzner
  firewall now that deploy no longer needs it (README TODOs).

---

## Original design questions (resolved)

- **How the runner reaches the box** → self-hosted `Ivy` runner on the
  tailnet SSHes to the box (reusing the app repo's `PROD_DEPLOY_SSH_*`
  vars/secret). Builds, if any, stay on GitHub `ubuntu-latest` runners.
- **What "deploy" does** → rsync repo to `/opt/swarm-infra`, then
  `bash /opt/swarm-infra/install.sh` (root; file is 644, so no `sudo`/`+x`).
- **Trigger** → push to `main` (plus `workflow_dispatch` for manual
  re-assert).
- **Delivery** → rsync `--delete` from the runner; no GitHub creds on the box.
