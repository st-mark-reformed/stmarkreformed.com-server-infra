# Plan: Deploy swarm-ingress-heal as versioned infrastructure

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

## Phase 1 — Repo reorg (make reality match the code)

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

## Phase 2 — CI validation job (gate before anything touches the box)

New workflow `.github/workflows/deploy.yml`, job `validate`,
`runs-on: ubuntu-latest`, triggered on `push` and `pull_request`:
- `actions/checkout@v4`
- `bash -n` on `install.sh` and `ingress-heal/*.sh`
- `shellcheck` on the same (honors the "syntax-check before done" golden
  rule).

## Phase 3 — Deploy job (on `Ivy`, rsync + install.sh)

Second job in the same workflow, `deploy`, `runs-on: Ivy`,
`needs: [validate]`, guarded `if: github.ref == 'refs/heads/main'`:

1. `actions/checkout@v4`.
2. Write `secrets.PROD_DEPLOY_SSH_PRIVATE_KEY` to a temp keyfile (chmod 600).
3. **rsync** the repo to the box (no git creds on the box, and `--delete`
   enforces the repo==server no-drift rule):
   ```
   rsync -az --delete \
     --exclude '.git' --exclude '.idea' \
     -e "ssh -i <keyfile> -o StrictHostKeyChecking=accept-new" \
     ./  ${USER}@${HOST}:/opt/swarm-infra/
   ```
4. Run the idempotent installer over SSH:
   ```
   ssh … "cd /opt/swarm-infra && sudo ./install.sh"
   ```
5. **Verify** (mirrors README "Verifying"): trigger a one-shot and assert the
   healthy no-op path, then confirm the timer is active:
   ```
   ssh … "systemctl start swarm-ingress-heal.service && \
          journalctl -u swarm-ingress-heal.service -n 5 --no-pager && \
          systemctl is-active swarm-ingress-heal.timer"
   ```
   Fail the job if the timer isn't `active`.
6. Always remove the temp keyfile (cleanup step, `if: always()`).

Target dir `/opt/swarm-infra` (conventional for host infra; the app repo
uses `/root/stmarkreformed.com`, so we keep infra separate). Deploy user is
root, so it can write there and run `install.sh`.

Triggers: `push` to `main` is primary. Also include `workflow_dispatch` — it
adds no auto-deploy risk and gives a manual "re-assert state" button,
matching the app repo. The `validate` job runs on PRs too; `deploy` is gated
to `main` only.

## Phase 4 — Prerequisites & first deploy

Human/GitHub-side (the human creates credentials; the workflow only
references them by name):

- Ensure the `Ivy` self-hosted runner is registered to / shared with this
  repo (org `st-mark-reformed`, same as the app repo). NB: the runner label
  in the working workflow is `Ivy` — match it exactly.
- Ensure `PROD_DEPLOY_SSH_USER`, `PROD_DEPLOY_SSH_HOST` (vars) and
  `PROD_DEPLOY_SSH_PRIVATE_KEY` (secret) are visible to this repo (org-level,
  or add them).
- First run: since the repo has no commits yet, the initial `push` to `main`
  triggers `validate` → `deploy`. Watch the Actions run; confirm the verify
  step logs `ingress healthy; nothing to do` and the timer is `active`.

## Files touched

- move + `git add` → `ingress-heal/swarm-ingress-heal.{sh,service,timer}`
  (files are currently untracked)
- first `git add` of `install.sh`, `README.md`, `CLAUDE.md`
- new `.github/workflows/deploy.yml` (jobs: `validate`, `deploy`)
- no changes to `install.sh` (path already correct) or the script logic
- no `.gitignore` changes (already committed; `.idea/` stays tracked)

## Verification (end-to-end)

1. Local: `bash -n install.sh ingress-heal/swarm-ingress-heal.sh` and
   `shellcheck` both clean.
2. PR: `validate` job green; `deploy` does not run.
3. Merge to `main`: full run green; deploy step's SSH verify shows
   `ingress healthy; nothing to do` and `systemctl is-active` → `active`.
4. Idempotency: re-run `workflow_dispatch`; second `install.sh` re-asserts
   the same state with no errors.
5. (Optional, real proof) reboot the box and check
   `journalctl -u swarm-ingress-heal.service -b`.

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
  `sudo ./install.sh`.
- **Trigger** → push to `main` (plus `workflow_dispatch` for manual
  re-assert).
- **Delivery** → rsync `--delete` from the runner; no GitHub creds on the box.
