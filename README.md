# fstack

Personal agent skill pack for Claude Code, Codex, Antigravity, and T3 Code.
Built for multi-machine development across Macs and remote VMs, with zero
personal tooling committed to project repositories.

Draws from [`tstack`](https://github.com/t3dotgg/tstack) (natural keyword
triggers, concise autonomous PR/review playbooks) and
[`pstack`](https://github.com/backnotprop/pstack) (verification discipline,
anti-slop rigor, cross-harness `SKILL.md` + `agents/openai.yaml` packaging).

## Skills

| Skill | Say | What it does |
| --- | --- | --- |
| [`f-mode`](skills/f-mode/SKILL.md) | *(auto / `"f-mode"`, `"plain words"`)* | Baseline operating discipline: result-first plain words, verify claims against live code, treat slowness as a bug, and enforce public-repo & merge/deploy gates. |
| [`offload`](skills/offload/SKILL.md) | `"offload"`, `"remote compute"`, `"run remote"`, `"use boat"` | Runs CPU/memory-heavy tests, typechecks, lint, builds, and checks on your configured compute provider (`boat`, `ssh`, or `local`) with warm stop/resume pools, cache reuse, and budget/secret guards. ([README](skills/offload/README.md)) |
| [`design-first`](skills/design-first/SKILL.md) | `"design first"`, `"draw first"`, `"paper first"` | Draws complete flows in Paper (light/dark, desktop/mobile) and blocks production code until approved, then checks the built UI against the approved boards. |
| [`spike`](skills/spike/SKILL.md) | `"spike"`, `"run a spike"`, `"probe"`, `"prove it first"` | Time-boxed empirical probe on a disposable branch/scratch dir: read-only, redacted, owner-separated auth steps, real benchmarks/observations, and a GO/NO-GO brief. |
| [`second-read`](skills/second-read/SKILL.md) | `"second read"`, `"fresh reader"`, `"adversarial review"` | Fast pre-PR review on a model from another provider focused on real bugs (correctness, isolation, concurrency, simplicity) to catch issues before CI and review bots. |
| [`review-loop`](skills/review-loop/SKILL.md) | `"review loop"`, `"review-loop"` | Uses Gemini Neon by default to review a diff in rounds, verify fixes, and report unresolved findings. |
| [`council`](skills/council/SKILL.md) | `"council"`, `"ask the council"` | Three flagship models across three providers in parallel for scored code audits (`council N`) or strategy/architecture/build-vs-buy decisions. |
| [`babysit`](skills/babysit/SKILL.md) | `"babysit"`, `"watch this PR"`, `"land PR"`, `"green to merge"` | Guides a PR through CI and Greptile reviews (`watch_pull_request`, `scripts/pr-score`, verified fixes, in-thread replies, flake separation) and stops at ready-to-merge. |
| [`stack-lead`](skills/stack-lead/SKILL.md) | `"stack build"`, `"lead stack"` | Orchestrates a multi-PR stacked build with parallel worktree builders, compaction-safe `progress.md`, pre-PR `second-read`, bottom-up assembly, `gh stack submit --open`, and handoff ready to try. |
| [`catch-up`](skills/catch-up/SKILL.md) | `"catch up"`, `"catch me up"` | Audits an older thread against live GitHub and `origin/main`: drops and settles if obsolete, or checks conceptual drift, modernizes, and posts a 15-second plain-English ELI5. |
| [`housekeep`](skills/housekeep/SKILL.md) | `"housekeep"`, `"clean disk"`, `"tidy machine"`, `"free space"` | Runs a read-only dry-run audit (`scripts/housekeep-scan`) of disk, stale merged worktrees, build/Docker caches, and idle remote VMs, then safely reclaims approved items. |

## How skills compose

- `stack-lead` calls `offload`, `second-read`, and `babysit`.
- `design-first` hands off to `stack-lead` once boards are approved.
- `spike` feeds verified constraints into `design-first` or `stack-lead`.
- `catch-up` uses `offload` for focused checks after rebasing.
- `housekeep` inspects and stops idle remote pools via `offload`.
- `f-mode` sets the baseline voice, verification bar, and safety gates across all of them.

## How keyword triggers work

You do not need slash commands. Mention a skill's trigger phrase naturally in
your prompt (for example, `"spike whether this API exposes team IDs"` or
`"babysit this PR"`), and your harness loads the matching `SKILL.md`.

For skills you want active automatically on a specific machine (like `f-mode`
or `offload` on a 16 GB laptop), add short pointers to that machine's global
instructions (`~/.claude/CLAUDE.md` or `~/.codex/AGENTS.md`) — never to a
project's `AGENTS.md`:

```md
Apply `f-mode` as my default style and safety baseline.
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

`install.sh` installs every skill into `~/.agents/skills/`, symlinks them into
`~/.claude/skills/`, `~/.codex/skills/`, `~/.cursor/skills/`, and
`~/.gemini/config/skills/` (Antigravity), marks bundled scripts executable,
and initializes starter configs in `~/.config/fstack/` without overwriting
existing ones.

## Machine-local configuration

Personal settings (compute provider, SSH hosts, budget caps) live in
`~/.config/fstack/*.conf` on each machine, never inside `fstack` or any project
repository. See [skills/offload/README.md](skills/offload/README.md) for
`offload.conf` options and provider setup (`boat`, `ssh`, `local`).

## Adding a skill

Each skill lives under `skills/<name>/`:

```text
skills/<name>/
├── SKILL.md            # YAML frontmatter (name + keyword-trigger description) and playbook
├── README.md           # Optional detailed setup, config keys, and examples
├── agents/
│   └── openai.yaml     # Display metadata and default prompt for Codex / OpenAI harnesses
└── scripts/            # Optional self-contained executable helpers
```

Keep skills short, deterministic, and harness-agnostic (use T3 Code MCP tools
when present; fall back cleanly to standard CLIs when outside T3 Code).

## License

[MIT](LICENSE)
