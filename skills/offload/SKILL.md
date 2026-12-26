---
name: offload
description: Trigger this if the user says 'offload', 'remote compute', 'run remote', or 'use boat', or whenever running CPU/memory-heavy tests, typechecks, lint, builds, or full checks on a machine configured for remote compute (~/.config/fstack/offload.conf).
---

# Offload

Run CPU- and memory-heavy commands (test suites, typechecks, lint, builds, full
repo checks) on the machine's configured remote compute provider instead of
hogging local CPU and RAM, while staying strictly budget-efficient.

All scripts live in `scripts/` beside this `SKILL.md`. Always invoke them via
their path relative to this skill directory (e.g.
`~/.agents/skills/offload/scripts/offload-run`). Never commit references to this
skill or its scripts into project repositories.

## What runs remotely vs locally

- **Offload (`scripts/offload-run` / `scripts/offload-check`):**
  - Test suites (`vitest`, `jest`, `pytest`, `cargo test`, `pnpm test`, etc.)
  - Typechecks (`pnpm typecheck`, `tsc`, `effect-tsgo`)
  - Repo-wide lint / format checks and builds (`pnpm build`, `pnpm check`)
  - Fuzz / random-seed sweeps
- **Keep local:**
  - Reading/editing files, `git` commands, GitHub CLI (`gh`), quick 1-second checks
  - Platform-specific tools that require this machine (macOS Electron/Xcode,
    iOS Simulator, Android Emulator, local dev servers you are interacting with)

## Commands

Run from any git repository or worktree (uncommitted and untracked non-ignored
files are synced automatically — no commit required):

- **Run one command remotely:**
  ```sh
  scripts/offload-run [--tier light|heavy] [--postgres] [--provider boat|ssh|local] -- <command...>
  ```
  - Use `--tier light` for `format:check` and lightweight single-file unit
    tests (routes to half-price 4 GB `small` VMs on Boat).
  - Use `--tier heavy` (default) for type-aware repo-wide `lint` (e.g.
    `oxlint-tsgolint`), multi-file test suites, `typecheck`, `build`, and
    DB/server tests (routes to 8 GB `default` VMs on Boat).
  - Pass `--postgres` only when the command needs a local Postgres container
    (e.g. `@zeke/db` or `@zeke/server` tests). Never start Postgres for
    frontend/unit runs.
- **Run smart checks (affected-first by default):**
  ```sh
  scripts/offload-check                # changed files + affected packages only (fast & cheap)
  scripts/offload-check --full         # full repo check once right before opening/updating a PR
  ```
- **Manage the warm pool:**
  ```sh
  scripts/offload-pool init            # verify provider & enforce budget guard (extra-starts fail)
  scripts/offload-pool status          # show active/stopped VMs and remaining budget
  scripts/offload-pool stop            # stop all running VMs now ($0/hr, disk kept 14 days on Boat)
  scripts/offload-pool refresh         # fast-forward warm VMs to latest origin/main
  scripts/offload-pool delete          # permanently delete pool VMs
  ```

## Credit-efficiency rules (non-negotiable)

1. **Never spawn raw provider VMs** (`boat new`, ad-hoc `boat run` loops, or
   long-TTL pools). Always go through `scripts/offload-run` /
   `scripts/offload-check`, which reuse warm stop/resume VMs, preserve `.turbo`
   and build caches, and auto-stop idle VMs after 10 minutes.
2. **Iterate with targeted commands and `offload-check` (affected-only).** Run
   `offload-check --full` only once before pushing/opening a PR — never after
   every small edit.
3. **Use `--tier light` for lightweight jobs** (Prettier `format:check`,
   single-file unit tests) to cut VM cost in half; keep type-aware `lint`,
   `typecheck`, builds, and multi-file test suites on `--tier heavy` (8 GB) so
   they don't OOM.
4. **Stop the pool when wrapping up a long session** (`scripts/offload-pool stop`)
   instead of waiting for the idle timer.
5. **Never send secrets to remote compute.** The scripts refuse secret-like
   files (`.env*`, `*.pem`, `*.key`, `.dev.vars`, `*credentials*`) and run
   without account secret injection (`--no-env`). Never bypass that check.
6. **Switching providers** is a 1-line edit in `~/.config/fstack/offload.conf`
   (`PROVIDER=boat`, `PROVIDER=ssh`, or `PROVIDER=local`) or via
   `FSTACK_COMPUTE_PROVIDER=<name>`. If remote credits or starts are exhausted,
   the scripts fall back cleanly to serialized low-priority local execution.
