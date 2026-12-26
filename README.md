# fstack

Personal agent skill pack for Claude Code, Codex, Antigravity, and T3 Code.
Built for multi-machine development across Macs and remote VMs, with zero
personal tooling committed to project repositories.

Draws from [`tstack`](https://github.com/t3dotgg/tstack) (natural keyword
triggers, concise execution playbooks) and
[`pstack`](https://github.com/backnotprop/pstack) (engineering discipline,
cross-harness `SKILL.md` + `agents/openai.yaml` packaging).

## Skills

| Skill | Say | What it does | Docs |
| --- | --- | --- | --- |
| [`offload`](skills/offload/SKILL.md) | `"offload"`, `"remote compute"`, `"run remote"`, `"use boat"` | Runs CPU/memory-heavy tests, typechecks, lint, builds, and checks on your configured compute provider (`boat`, `ssh`, or `local`) with warm stop/resume pools, cache preservation, affected-first checks, and budget/secret guards. | [README](skills/offload/README.md) |

## How keyword triggers work

You do not need to memorize slash commands. Mention a skill's trigger phrase in
your normal prompt (for example, `"fix the flaky test and offload checks"`), and
your harness loads the matching `SKILL.md` automatically.

For skills you want active on every thread on a specific machine (like
`offload` on a 16 GB laptop), add a one-line pointer to that machine's global
instructions (`~/.claude/CLAUDE.md` or `~/.codex/AGENTS.md`) — never to a
project's `AGENTS.md`:

```md
For CPU/memory-heavy tests, typechecks, lint, builds, and full checks, use the `offload` skill.
```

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

`install.sh` copies every skill into `~/.agents/skills/`, symlinks them into
`~/.claude/skills/` and `~/.codex/skills/`, marks bundled scripts executable,
and initializes starter configs in `~/.config/fstack/` without overwriting
existing ones.

## Machine-local configuration

Personal settings (compute provider, SSH hosts, model preferences, budget caps)
live in `~/.config/fstack/*.conf` on each machine, never inside `fstack` or any
project repository. That keeps the skills reproducible across every laptop and
VM while letting each host pick its own backend.

## Adding a skill to `fstack`

Each skill is self-contained under `skills/<name>/`:

```text
skills/<name>/
├── SKILL.md            # YAML frontmatter (name + keyword-trigger description) and playbook
├── README.md           # Optional setup, config keys, and examples
├── agents/
│   └── openai.yaml     # Display metadata and default prompt for Codex / OpenAI harnesses
└── scripts/            # Optional self-contained helper scripts (executable)
```

Keep skills short, deterministic, and harness-agnostic (use T3 Code MCP tools
when present; fall back cleanly to standard CLIs when outside T3 Code).

## License

[MIT](LICENSE)
