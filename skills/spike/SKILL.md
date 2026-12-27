---
name: spike
description: Trigger this if the user says 'spike', 'run a spike', 'probe', or 'prove it first' to answer an uncertain technical, API, performance, or cost question empirically before designing or building.
---

# Spike

Answer an uncertain technical question with real measurements or live API
evidence before committing to an architecture or PR stack.

## Rules

1. **Start with sharp, falsifiable questions:**
   - Write 2–5 numbered questions that docs or reading code alone cannot settle
     (exact API payloads, rate limits, latency/cost numbers, platform limits,
     compatibility).
2. **Isolate everything:**
   - Work in a disposable branch (`feat/spike-<short-name>`) or temp scratch
     folder. Never push to `main`, never open a PR unless asked, and never
     commit scratch probes, manifests, or logs into the repo.
   - Keep external probes **strictly read-only**: never post, mutate, invite,
     or modify real user/team resources.
   - **Never print secrets or PII:** hash or redact IDs, and print only flags,
     counts, headers, exit codes, and timings — never message bodies, emails,
     names, or tokens.
3. **Split agent prep from owner auth (when real credentials/OAuth are needed):**
   - Never sign in, approve an OAuth screen, or type credentials yourself.
   - **Step A (agent):** Build the minimal dev-only flag/probe (behind an
     off-by-default env flag), write a quick unit test with fake responses to
     prove redaction and edge cases, and run focused checks.
   - **Step B (owner):** Give short, exact, ordered steps for the user to
     authorize in a test workspace/account and run or hand back the trigger.
   - **Step C (agent):** Run the read-only probe, record exact observations,
     and clean up any temporary containers, VMs, or scratch files.
4. **Prove with real numbers, not hand-waving:**
   - For performance or cost spikes, benchmark real workloads side-by-side
     (baseline vs candidate), measure variance/failure modes, and report real
     wall-clock times and dollar costs.

## Deliverable

End with a short decision brief:

- **Questions answered:** mark each as **Observed** (with exact numbers/fields),
  **Docs-only**, or **Still unknown**.
- **Constraints & surprises:** rate limits, plan gates, edge cases, or hidden
  costs found.
- **Recommendation:** **GO**, **NO-GO**, or **ALTERNATIVE**, plus whether to
  discard the spike branch or turn the findings into a spec/`design-first`/build.
- **Cleanup receipt:** confirm all temporary VMs, processes, and scratch files
  were removed.
