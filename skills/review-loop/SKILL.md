---
name: review-loop
description: Use when the user says "review loop", "review-loop", or asks for repeated independent code review and fixes before or after opening a PR.
---

# Review Loop

Have one independent reviewer check the diff, fix confirmed problems, and
recheck changes until approved or out of rounds. Keep the patch small.

## Choose the reviewer

Default to **Gemini Neon** unless the user names another model. In T3 Code,
check `orchestrator_capabilities` once per thread and use a fresh
`delegate_task` with `role: "review"` for each round. Select the advertised
Antigravity provider and Gemini Neon model (`gemini-4-neon`) in `target`.
Outside T3 Code, use a fresh native subagent on the selected model. If the
model is unavailable, report that and ask before switching. Run one reviewer
at a time and prohibit further delegation.

## Scope and budget

- Allow up to three rounds, or five for security, auth, permissions, data
  loss, concurrency, or at the user's request.
- Inspect `git status --short`. Exclude unrelated work and clarify any overlap
  you cannot separate. For uncommitted changes alone, use `HEAD` as the base.
  For a branch, fetch the base remote and run
  `git merge-base HEAD origin/<base-branch>` with the actual remote and branch.
- Record `git diff --shortstat <base>` and account separately for untracked
  files. Run relevant checks and note any pre-existing failures.
- Give the reviewer access to the exact diff. For a separate checkout, supply
  a reachable commit or the complete scoped `git diff --binary <base>` plus
  in-scope untracked files. Keep secrets out of the brief.

## First review

Fill in this brief with the actual scope and results.

```text
Review only. Do not edit, commit, push, comment on PRs, or delegate.
Repository and base SHA: <absolute path and SHA>
Changes: <git diff command and untracked paths, or supplied patch>
Intent: <expected behavior>
Out of scope: <boundaries>
Checks: <results, including failures and skipped checks>

Read surrounding code and callers. Identify broken behavior and mismatches
with intent. Suggest the smallest fix. Flag code, guards or tests that can
be deleted, trimmed or folded. Skip style and polish. Request a test only
for a realistic regression and explain why current checks would miss it.

Use blocker for broken intent, should for a real bug callers will hit,
and nit for everything else. Give each finding a stable ID.
VERDICT: APPROVE or CHANGES
R1 [blocker|should|nit] <file>:<line> <failure scenario>. Fix: <suggestion>
```

## Fix and recheck

1. Verify each finding and severity against the code. Dispute incorrect
   claims with a location, test, or output. Briefly record declined nits
   and out-of-scope requests. Treat speculative cases and unsupported test
   requests as nits.
2. Make the smallest fix for each confirmed bug. Prefer removing unnecessary
   code. Prove the fix and keep regression tests that meet the repo's bar.
   Rerun affected checks and compare diff size against the starting point.
   If review edits grow the patch substantially, stop and consult the user.
3. Repeat only for open blockers or should items, or if behavior changed
   since review. With no open substantive issues, stop for nits alone or
   edits limited to docs, comments, formatting, or redundant test removal.
4. Include the original brief, fixes, objections with evidence, and changes
   since the previous round. Ask the reviewer to check only open findings
   and changed code, marking each prior ID `resolved` or `still open` with
   a reason.

## Finish

Approve only when the current behavior has been reviewed and no blocker or
should remains. If stuck or out of rounds without approval, summarize both
sides of each dispute and any unreviewed changes for the user to decide.

Never push during the loop. Push after approval only when requested. When
updating an authorized PR description, place this above the model credit.

`Reviewed with review-loop: <N> rounds with <model display name>. Verdict: approved.`

Report the verdict, round count, actual model, diff size before and after,
fixes, declined findings, check results, and whether you pushed.

Adapted from [tstack's sol-loop](https://github.com/t3dotgg/tstack/blob/main/skills/sol-loop/SKILL.md)
under the [MIT license](LICENSE).
