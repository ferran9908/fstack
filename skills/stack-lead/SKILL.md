---
name: stack-lead
description: Trigger this if the user says 'stack build', 'lead stack', or asks to orchestrate a multi-PR stacked feature build with parallel builders, reviews, assembly, and stacked PR submission.
---

# Stack Lead

Lead a multi-PR stacked build end-to-end with parallel builders, cross-model
pre-PR reviews, clean bottom-up assembly, and zero premature merges.

Works together with `offload`, `second-read`, and `babysit`.

## Operating model

You are the **lead**; delegated builders write the code. Never bloat your own
checkout with half-finished parallel edits, and never touch the user's primary
checkout directory when working in a dedicated lead worktree.

## Persistent state ledger (compaction-safe)

Before spawning builders, create a private working directory outside the repo
(e.g. `~/.local/state/fstack/stacks/<slug>/`) with:
- `SPEC.md`: approved scope, design references, and PR split (1..N).
- `progress.md`: updated after every milestone with current branches, SHAs, PR
  numbers, Greptile scores, open findings, and known overlaps. Never commit
  these files or quote private paths in PRs.

## Execution loop

1. **Plan & partition cleanly:**
   - Split work into small, reviewable, compiling PRs (each with clear file
     ownership so parallel builders rarely collide; at most one unmerged DB
     migration per active track).
   - Pin a clean base commit on `origin/main` so parallel tracks stay coherent.
2. **Delegate parallel builders (up to 4 at once):**
   - Spawn isolated worktree builders (`delegate_task` with
     `isolation: "worktree"` in T3 Code), each starting from
     `git fetch origin && git switch -c <branch> <base>`.
   - Each builder builds one PR at a time, runs affected checks via `offload`,
     and stops after each PR with exact proof of what was tested.
3. **Second-read before opening each PR:**
   - Run `second-read` (fresh model on another provider) on every built PR to
     catch privacy, isolation, concurrency, and simplicity issues before
     publishing. Verify findings against code and have the builder fix real
     ones first.
4. **Assemble bottom-up in one lead worktree:**
   - Cherry-pick each reviewed PR onto the one below in stack order.
   - After each assembly step, run `offload-check` on the top commit to catch
     cross-PR integration breaks early.
5. **Submit the linked stack bottom-up:**
   - Open PRs in stack order (`pull_request_create` / `gh stack submit --open`,
     never draft unless asked), keeping PR bodies concise (`Why`, `What changes`,
     `Testing` — honest about anything not directly run).
   - Use `babysit` on each PR for CI and Greptile `5/5`.
6. **Updating published stack layers:**
   - **Never rebase, amend, or force-push a published stack branch.** Add new
     commits to the lower PR, then merge the lower branch forward into each
     branch above it with merge commits.
   - Re-pick unpublished branches cleanly on top of the updated base.
7. **Final check & handoff (never merge without explicit yes):**
   - Once every PR in the stack is green and `5/5` (or `4/5` with zero open
     P0/P1 findings), merge latest `main` bottom-up through the stack if needed,
     run one final `offload-check --full` (plus any platform-only check such as
     `electron-check` locally), and report:
     - Summary table of all PRs, scores, and checks.
     - Short step-by-step instructions for the user to try it locally.
     - Exact merge command (e.g. `gh stack merge <id> --merge --yes`) ready for
       when the user gives the go-ahead.
   - Never merge, deploy, tag, or release without explicit authorization.
