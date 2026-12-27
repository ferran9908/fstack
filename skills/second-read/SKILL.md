---
name: second-read
description: Trigger this if the user says 'second read', 'fresh reader', or 'adversarial review', or before opening a non-trivial PR to catch real bugs with a model from another provider.
---

# Second Read

Get a fast, independent adversarial code review from a fresh model on **another
provider** before opening or updating a PR (catching P0/P1 bugs locally saves
slow CI and review-bot rounds).

## How to run it

1. **Pick a different provider than the author:**
   - In T3 Code, call `orchestrator_capabilities` (if not called yet in this
     thread) and launch one read-only `delegate_task` (`role: "review"`) on a
     strong model from a different provider than the model that wrote the code.
   - Outside T3 Code, use a fresh subagent with no shared editing history.
2. **Give the reviewer complete context:**
   - Original goal / spec and any non-negotiable repo invariants.
   - Exact base ref and commit SHA (or paste the full `git diff --binary` +
     uncommitted/new files if unpushed and reviewing in a separate worktree).
3. **Focus strictly on real risks (no style nits):**
   - Correctness, edge cases, state transitions, and partial-failure handling.
   - Auth, tenant/workspace isolation, PII/secret exposure, and input trust
     boundaries.
   - Concurrency, races, resource leaks, and lock/transaction safety.
   - Unnecessary complexity, duplicated logic, or slow queries/tests.
   - Ask for severity labels (**P0 / P1 / P2**), exact `file:line` references,
     and concrete failure scenarios — never deduct points for missing low-value
     tests when behavior is already proved.

## Acting on findings

- **Verify every finding against the actual code** before changing anything.
  Reviewers hallucinate; do not blindly apply unverified suggestions.
- Fix confirmed P0/P1 bugs and clear P2s cleanly, add a targeted regression
  test only when it proves a real bug, and re-run affected checks (`offload`).
- Dismiss false positives with a one-line code-grounded reason and do not let
  review churn inflate PR scope.
- Report a short summary: confirmed fixes applied, dismissed false positives,
  and whether the diff is ready to open/push.
