---
name: tdd-split
description: TDD Split Agents procedure from global CLAUDE.md (main loop = dispatcher, serial behavior slices, tdd-tester RED → opus test check → tdd-coder GREEN, hash-verified tests). Trigger - user asks TDD ("TDD", "làm TDD", "test-driven", "red-green-refactor"). Use when the user asks for TDD, before dispatching any tdd-tester / tdd-coder agent.
---

# TDD Split Agents

Trigger: user asks TDD. Main = dispatcher (plan/brief/verify, never edits tests/impl). Slices SERIAL; next slice → SendMessage same pair (model change → fresh agent).
0. Behavior slices, simplest first, each with case list (input → expected, edges) by `opus`; show plan → dispatch, no wait. Tester `sonnet`; coder per Edit Routing tier (CLAUDE.md Edit Model Routing). Brief: spec + cases + rules.
1. `tdd-tester` (spec + interface + cases) → RED, right reason.
2. Heavy logic/business → `opus` checks test diff: all cases, real asserts; gap → SendMessage tester, 2nd fail → fresh `opus` tester. Then `git status` tests → `git hash-object`.
3. `tdd-coder` (spec + test paths) → GREEN → refactor.
4. Main: hashes unchanged (else reject, redo) + rerun tests. Done → full suite via queue wrapper (CLAUDE.md Heavy Run Queue).
Roles enforced `tdd-role-guard.sh`.
