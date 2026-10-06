---
name: tdd-split
description: TDD Split Agents procedure from global CLAUDE.md (main loop = dispatcher, serial behavior slices, tdd-tester RED → opus test check → tdd-coder GREEN, hash-verified tests). Trigger - user asks TDD ("TDD", "làm TDD", "test-driven", "red-green-refactor"). Use when the user asks for TDD, before dispatching any tdd-tester / tdd-coder agent.
---

# TDD Split Agents

Trigger: user asks TDD. Main = dispatcher (plan/brief/verify, never edits tests/impl). Slices SERIAL; next slice → SendMessage same pair (model change → fresh agent).
0. `opus` designs, `sonnet` executes: opus = main loop (below opus → opus agent). Behavior slices, simplest first, each with case list (input → expected, edges) by `opus`; show plan → dispatch, no wait. Tester + coder = `sonnet` (coder: hard slice → model dialog, step 3). Brief: spec + cases + rules.
1. `tdd-tester` (spec + interface + opus case list) → RED, right reason.
2. Heavy logic/business → `opus` checks test diff: all cases, real asserts; gap → SendMessage tester, 2nd fail → fresh `opus` tester. Then `git status` tests → `git hash-object`.
3. `opus` implementation plan for the slice (files, functions, minimal approach, edge handling) → `tdd-coder` (spec + test paths + plan) → GREEN → refactor. Normal slice → spawn with `model: "sonnet"` (no dialog); hard slice (heavy logic/business) → spawn without `model` → model dialog (Sonnet default).
4. Main: hashes unchanged (else reject, redo) + rerun tests. Done → full suite via queue wrapper (CLAUDE.md Heavy Run Queue).
Roles enforced `tdd-role-guard.sh`.
