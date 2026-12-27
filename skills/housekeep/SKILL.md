---
name: housekeep
description: Trigger this if the user says 'housekeep', 'clean disk', 'tidy machine', 'free space', or 'clean worktrees' to inspect and safely reclaim disk space, RAM, stale git worktrees, caches, and idle remote VMs.
---

# Housekeep

Safely reclaim disk space, memory, stale worktrees, build caches, and idle
remote compute without ever touching active work or user data.

## Step 1: Dry-run scan first (never delete blindly)

Always run `scripts/housekeep-scan` first. It is strictly read-only and prints
a breakdown of:

1. **Disk & memory headroom** (`df -h`, RAM pressure).
2. **Git worktrees & stale merged branches** (separating clean merged worktrees
   from dirty or unmerged ones).
3. **Caches & build artifacts** (`~/.t3/worktrees`, `~/.t3/caches`, pnpm store,
   Electron cache, Turbo caches, `/tmp` agent/test leftovers, Xcode/Gradle if
   present).
4. **Docker / OrbStack** reclaimable image and build-cache space (if running).
5. **Idle remote VMs** (via `~/.agents/skills/offload/scripts/offload-pool status`
   if `offload` is installed).

## Step 2: Classify Safe vs Ask-First

- **Safe to clean after showing sizes (or immediately if user already asked to
  free space):**
  - Stopping idle remote compute VMs (`offload-pool stop` — keeps disk 14 days
    at `$0/hr` on Boat).
  - Stale `/tmp/zeke-*`, `/tmp/fstack-*`, and temp test folders older than 24h
    with no active owning PID.
  - Clean, **already-merged** local git worktrees (zero uncommitted changes,
    zero unpushed commits, branch already in `origin/main`).
  - Dangling Docker build cache / unused images (`docker builder prune -f` —
    **never** `docker volume prune` or stopping active dev DB containers).
  - Regenerable caches (`.turbo`, `pnpm store prune`, old Electron downloads).
- **Never touch without explicit per-item confirmation:**
  - Any worktree with uncommitted changes, untracked files, or unpushed commits.
  - Any local database container or volume (e.g. Postgres dev DB).
  - User documents, `~/.ssh`, credentials, or active T3 Code thread history.

## Step 3: Report receipt

Show a compact before/after table: **Free disk before → after**, exact items
removed or stopped, and anything skipped because it was dirty or unmerged.
