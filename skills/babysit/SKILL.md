---
name: babysit
description: Trigger this if the user says 'babysit', 'watch this PR', 'land PR', or 'green to merge' to guide a pull request through CI checks and review bots (including Greptile) until ready to merge.
---

# Babysit

Monitor a PR through CI and automated reviews, fix confirmed issues cleanly,
and report when it is ready to merge.

## Waiting (never poll)

- **In T3 Code:** Handle all current checks and review threads first, then call
  `watch_pull_request` and end your turn. Call `unwatch_pull_request` before
  handing back, blocking, or asking the user a question.
- **Outside T3 Code:** Inspect status on demand with `scripts/pr-score <pr> [--repo owner/name]`
  (never write `sleep` polling loops).
- If a wake requires no action, end your turn silently instead of posting
  "still waiting".

## Handling review bots (Greptile, CodeRabbit, etc.)

1. **Always check the score for the CURRENT head SHA** (`scripts/pr-score <pr>`
   shows head SHA, latest Greptile score + reviewed commit, open threads, and
   check status in one call). Never trust a stale score from an older commit.
2. **CodeRabbit "Review skipped"** needs no action and never blocks a merge.
3. **Verify every review finding against the actual code:**
   - **Real bug:** fix it cleanly in a new commit (never amend or force-push a
     published stacked PR branch), add a focused test if it proves the bug,
     and verify via `offload` before pushing.
   - **False positive or out-of-scope nit:** refute it concisely with code
     references or a test proving why current behavior is right. Never game
     scores or bloat the PR chasing style nits.
4. **Reply in-thread before resolving:**
   - Post a clear, non-empty answer in every addressed thread (never resolve a
     thread silently without replying).
   - Once fixes are pushed and threads answered, comment `@greptileai` on the
     PR to trigger a fresh review on the new head.

## Handling CI failures

- Inspect the actual failing log (`ci_logs` in T3 Code or `gh run view --log-failed`).
- Separate **real breaks** (fix + re-verify before pushing) from **unrelated
  flakes** (confirm against `main` before rerunning with `ci_rerun`, and note
  the flake clearly).
- Check `git fetch origin` before declaring ready: if the base branch moved
  with conflicts or semantic drift, update the branch (merge commit for
  published stacked branches; rebase for unstacked private PRs).

## Merge gate

- **Never merge unless the user explicitly authorized merging** in the current
  thread.
- When all required checks are green, Greptile is `5/5` (or `4/5` with zero
  open P0/P1 threads) on the current head SHA, and the PR is mergeable:
  unwatch (`unwatch_pull_request`), report the PR link, head SHA, score, and
  check state, and hand back (or merge only if authorized).
