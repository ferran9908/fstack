---
name: design-first
description: Trigger this if the user says 'design first', 'draw first', or 'paper first', or asks to design screens/flows in Paper and wait for approval before building.
---

# Design First

Align on the exact user-visible design before writing a single line of
production code.

## Hard gate: design only until approved

- **Write zero application code** and create zero code branches until the user
  explicitly approves the designs (for example, `"approved, build"` or
  `"looks good, start building"`).
- Do not silently skip platforms or states: cover every screen and state the
  change touches.

## Steps

1. **Ground in the real product first:**
   - Read the existing UI components, design tokens, and copy conventions in the
     codebase so designs match real tokens, spacing, type scale, and platform
     constraints (desktop, web, mobile).
   - Check existing Paper files/pages if Paper MCP tools are available; never
     start from scratch if an active design page already exists.
2. **Draw complete, concrete boards:**
   - Show **light and dark** themes when the product supports both.
   - Show **desktop and mobile** layouts when both are affected.
   - Include empty, loading, error, hover/focus, and edge states (long titles,
     narrow windows, multi-item counts) where they matter.
   - Use realistic domain content — never lorem ipsum.
3. **Present decisions concisely:**
   - Link or screenshot the boards clearly.
   - Call out anything that intentionally differs from current app behavior.
   - List only the real open product decisions (numbered, recommendation first)
     and stop to wait for approval.
4. **Enforce design fidelity during build:**
   - Once approved, treat approved boards as the spec: anything user-visible
     that must differ during implementation requires the user's explicit yes.
   - Before opening a PR (or handing off to `stack-lead`), compare the built
     screens side-by-side against the approved boards in light and dark mode
     and fix any drift.
