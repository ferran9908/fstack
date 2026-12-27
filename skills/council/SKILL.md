---
name: council
description: Trigger this if the user says 'council' or 'ask the council' for a multi-model code audit or strategic/architectural decision across three different providers.
---

# Council

Run three independent, read-only flagship models from **three different
providers** in parallel (Claude, OpenAI/Codex, and Gemini — or whichever models
the user names) at high reasoning effort, then synthesize one grounded verdict.

Works in two modes — pick based on the request:

## Mode A: Code audit (`council` or `council N` on a branch/PR)

1. Address obvious open comments and run checks first (via `offload` if
   configured).
2. Dispatch 3 parallel read-only delegates (`delegate_task`, `role: "review"`
   in T3 Code) with the diff, goal, and repo invariants. Ask each for:
   - A score out of 10.
   - Concrete bugs only (correctness, security/isolation, concurrency, data
     loss, performance). Explicitly tell them to flag low-value/bloated tests
     and not penalize narrow fixes that already have direct proof.
3. **Wait for all three to finish the round before editing.** Verify every
   finding against the code. Fix confirmed bugs, reject hallucinations/nits,
   and fight scope creep (stop and check with the user if review changes start
   growing the PR materially).
4. Run a fresh round (with prior findings and fixes) until every delegate hits
   the target score (`N/10`, default `9/10`) or agrees no real issues remain.
5. Report all scores and confirmed fixes in the thread. If a PR is open, update
   the PR description (do not add a noisy comment) with:

   ```markdown
   ## Council review

   Rounds: 2

   | Delegate | Round 1 | Round 2 |
   | --- | --- | --- |
   | Claude | 7/10 | 9/10 |
   | OpenAI | 8/10 | 10/10 |
   | Gemini | 7/10 | 9/10 |
   ```

   Write `no score` if a delegate omits one; never invent a score.

## Mode B: Strategy, architecture, or build-vs-buy decision

1. Frame the exact decision, constraints (budget, timeline, maintenance load,
   non-negotiables), and candidate options.
2. Dispatch 3 parallel read-only delegates across 3 providers. Ask each for:
   - A clear pick (no fence-sitting), top 3 reasons grounded in evidence/code,
     biggest hidden risk, and what would change their mind.
3. Synthesize into one concise comparison table (**Model | Pick | Key argument
   | Main risk**), call out where all three agree vs diverge, and end with one
   recommended next step.
