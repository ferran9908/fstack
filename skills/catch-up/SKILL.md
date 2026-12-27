---
name: catch-up
description: Trigger this if the user says 'catch up' or 'catch me up' on an older thread, branch, or PR to decide whether to drop and clean it up or modernize and summarize it in plain English.
---

# Catch Up

Bring the user back into flow on an older thread in 15 seconds — or cleanly
drop and settle it if the work is already obsolete.

A `"catch up"` request authorizes closing this thread's own obsolete PRs/issues,
updating this thread's own unstacked branch with `--force-with-lease` after a
clean rebase, cleaning up task-started resources strictly by handle, and
settling the thread on Drop. Never merge a PR or close a teammate's PR.

## 1. Verify against live reality first

Run `git fetch origin` and check live GitHub + the current default branch:

- Was this thread's PR already merged or closed?
- Does the problem still exist on `origin/main` (not already fixed, removed,
  or replaced by a newer design)?
- Is another PR already further along or merged?
- Is it still worth the user's attention?

Choose **DROP** only when the evidence is unambiguous. Choose **CONTINUE** when
the work still matters or is a borderline call.

## 2A. DROP — close, clean up, settle

1. **Close:** Close this thread's own open PR(s) and obsolete issues with a
   clear one-line reason. If closing in favor of another open PR, leave any
   shared issue open for that PR to close.
2. **Clean up:** Stop only resources this thread created, strictly by exact
   handle (task ID, verified PID, branch/temp dir name) — never by port or
   broad process name. Leave uncommitted user files untouched and note them.
   In T3 Code, call `unwatch_pull_request` if watching.
3. **Settle:** If every cleanup succeeded, call `t3_thread_organize` (`settle`)
   in T3 Code and post a brief receipt explaining why it was dropped. If any
   step failed, report the blocker and leave the thread unsettled.

## 2B. CONTINUE — check drift, modernize, ELI5

1. **Check conceptual drift (not just git conflicts):**
   - Inspect commits merged to `origin/main` since divergence for changed APIs,
     schemas, invariants, or moved/deleted files.
   - If the goal still holds but the old implementation no longer fits, stop
     before pushing and propose the smallest clean rework in the summary.
   - Otherwise, if the branch is clean and unstacked, rebase onto fetched base
     (use a disposable worktree if the active checkout is dirty), check intent
     with `git range-diff`, run focused checks (via `offload` if configured),
     and push with `--force-with-lease` against the pre-rebase head SHA.
   - For published stacked branches, do not force-push; note whether a merge
     from `origin/main` is needed.
2. **Plain-English 15-second summary** (leave thread unsettled, no commit
   play-by-play):
   - **What this is:** one sentence on the problem and why it still matters.
   - **Where it's at:** PR/branch link, what's built, rebase/rework status,
     and live CI/review state.
   - **What's left:** 1–3 concrete bullets on real blockers or remaining work.
   - **Next step:** one specific decision or action, recommendation first.
