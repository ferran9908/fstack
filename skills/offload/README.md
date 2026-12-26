# offload

Provider-agnostic remote compute for CPU- and memory-heavy agent commands
(test suites, typechecks, lint, builds, full repo checks, and fuzz runs).

## Trigger phrases

Say `"offload"`, `"remote compute"`, `"run remote"`, or `"use boat"` in any
prompt — or add a one-line global instruction on machines that should always
offload heavy checks.

## Commands

All scripts live in `scripts/` (installed at `~/.agents/skills/offload/scripts/`):

| Command | Purpose |
| --- | --- |
| `offload-run [--tier light\|heavy] [--postgres] [--provider NAME] -- <cmd...>` | Syncs the current git worktree (committed + uncommitted + untracked non-ignored files) and runs `<cmd...>` on the configured provider. |
| `offload-check [--affected\|--full] [--provider NAME]` | Default `--affected` runs format, lint, and `pnpm check:affected` on a single heavy (8 GB) VM (starting Postgres only when DB/server/shared changed). `--full` runs static checks (`format:check`, `lint`, `typecheck`, `build`) and tests (concurrency-capped to `nproc/2`) in parallel across two heavy VMs once before opening/updating a PR. |
| `offload-pool <init\|status\|stop\|refresh\|delete> [--provider NAME]` | Manages warm pools, enforces provider budget guards, shows status/billing, stops idle VMs, or fast-forwards warm VMs to latest `origin/main`. |

## Configuration (`~/.config/fstack/offload.conf`)

Switch providers on any machine by changing `PROVIDER`:

```sh
# Providers: boat | ssh | local
PROVIDER=boat

# Boat.dev ($20/mo plan defaults)
BOAT_POOL_SIZE=3          # max warm VMs (1 light + up to 2 heavy)
BOAT_IDLE_STOP_SECS=600   # auto-`boat stop` after 10 min idle ($0/hr, disk kept 14 days)
BOAT_TTL_SECS=1800        # hard 30-minute safety cap
BOAT_LIGHT_TYPE=small     # $0.018/hr (4 GB: format:check, single-file tests)
BOAT_HEAVY_TYPE=default   # $0.036/hr (8 GB: type-aware lint, typecheck, builds, test suites, db/server)
BOAT_MAX_STEAL=25         # drop noisy-neighbor VMs once on creation

# Generic SSH dev box (used when PROVIDER=ssh)
# SSH_HOST=my-devbox
# SSH_WORK_ROOT=/tmp/offload-work
```

Override per command with `--provider <name>` or `FSTACK_COMPUTE_PROVIDER=<name>`.

## Provider setup

### Boat.dev (`PROVIDER=boat`)

```sh
curl -fsSL https://boat.dev/install | sh
boat onboard
~/.agents/skills/offload/scripts/offload-pool init
```

`offload-pool init` verifies auth and runs `boat billing extra-starts fail` so
scripts can never silently charge extra-start overage fees to your wallet.

How it stays budget-efficient:
- Reuses warm VMs via `boat stop` / `boat resume --no-wait` (disk kept 14 days at `$0/hr` on the `$20/mo` plan) instead of creating throwaway VMs or leaving 8-hour pools running.
- Auto-stops each VM after `BOAT_IDLE_STOP_SECS` of inactivity.
- Preserves `.turbo`, `node_modules/.cache`, and `*.tsbuildinfo` across runs and dynamically fast-forwards the VM base commit when patches grow past 512 KB.
- Starts Postgres Docker only when `--postgres` is passed (or auto-detected for DB/server tests).
- Falls back cleanly to `local` (serialized, `nice -n 20`) if free starts or credits run out.

### Generic SSH host (`PROVIDER=ssh`)

Configure an SSH alias in `~/.ssh/config` with key auth (`BatchMode=yes`), set
`PROVIDER=ssh` and `SSH_HOST=<alias>` in `~/.config/fstack/offload.conf`, and
run `offload-pool init`.

### Local fallback (`PROVIDER=local`)

Serializes heavy commands one at a time at background priority (`taskpolicy -b
nice -n 20` on macOS, `nice -n 20` on Linux).

## Secret safety

- Remote runs refuse any modified or untracked secret-like files (`.env`,
  `.env.*` except `.env.example`/`.sample`/`.template`/`.dist`, `*.pem`,
  `*.key`, `*.p12`, `*.pfx`, `.dev.vars`, `id_rsa`/`id_ed25519`,
  `credentials*.json`, `.npmrc`) with exit code `76`.
- Boat VMs always launch with `--no-env` so account secrets are never injected.

## Adding a custom provider

Create `scripts/providers/<name>.sh` implementing:
- `provider_init`
- `provider_status`
- `provider_run <tier> <need_pg> <cmd...>`
- `provider_stop_all`
- `provider_delete_all`
- `provider_refresh`

Then set `PROVIDER=<name>` in `~/.config/fstack/offload.conf`.
