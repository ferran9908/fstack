# fstack

Personal agent skills for Claude Code, Codex, and Antigravity. Invoke any skill
by its trigger phrase — no manual slash command required.

## Skills

| Skill | Say | What it does |
| --- | --- | --- |
| `offload` | `"offload"`, `"remote compute"`, `"run remote"`, `"use boat"` | Runs CPU/memory-heavy tests, typechecks, builds, and checks on remote compute with warm stop/resume pools, cache reuse, affected-first checks, and budget guards. Provider-agnostic (`boat`, `ssh`, `local`). |

## Install on any machine or VM

### Option 1: `skills` CLI (recommended)

```sh
npx skills add ferran9908/fstack -g
```

### Option 2: Clone + `./install.sh`

```sh
git clone https://github.com/ferran9908/fstack.git ~/workspace/fstack
~/workspace/fstack/install.sh
```

`install.sh` installs skills into `~/.agents/skills/`, symlinks them into
`~/.claude/skills/` and `~/.codex/skills/`, and creates a starter config at
`~/.config/fstack/offload.conf` if one does not exist.

## Configure your compute provider

Edit `~/.config/fstack/offload.conf` on each machine (kept outside every repo):

```sh
# Switch providers anytime by changing this single line: boat | ssh | local
PROVIDER=boat

# Boat.dev ($20/mo friendly defaults)
BOAT_POOL_SIZE=3
BOAT_IDLE_STOP_SECS=600
BOAT_TTL_SECS=1800
BOAT_LIGHT_TYPE=small
BOAT_HEAVY_TYPE=default
BOAT_MAX_STEAL=25

# Or switch to any SSH dev box:
# PROVIDER=ssh
# SSH_HOST=my-devbox
# SSH_WORK_ROOT=/tmp/offload-work
```

### One-time Boat setup on a new machine

```sh
curl -fsSL https://boat.dev/install | sh
boat onboard
~/.agents/skills/offload/scripts/offload-pool init
```

`offload-pool init` runs `boat billing extra-starts fail` so runaway scripts can
never charge extra-start fees to your wallet.

## Make it automatic on a machine

To make agents always offload heavy commands without even typing `"offload"`,
add one line to your machine's global agent instructions (`~/.claude/CLAUDE.md`
or `~/.codex/AGENTS.md`):

```md
For CPU/memory-heavy tests, typechecks, lint, builds, and full checks, use the `offload` skill.
```

## Adding a new provider

Drop a new file under `skills/offload/scripts/providers/<name>.sh` implementing:
`provider_init`, `provider_status`, `provider_run`, `provider_stop_all`,
`provider_delete_all`, and `provider_refresh`. Then set `PROVIDER=<name>` in
`~/.config/fstack/offload.conf`.

## License

[MIT](LICENSE)
