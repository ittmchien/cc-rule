---
name: tdd-split
description: SDD → TDD Split Agents (opus spec + review, serial slices, tdd-tester RED via Codex → tdd-coder GREEN, hash-verified tests). Trigger - user asks TDD or SDD ("TDD", "làm TDD", "test-driven", "red-green-refactor", "SDD", "spec-driven"). Load before writing a spec or dispatching any tdd-tester / tdd-coder agent.
---

# SDD → TDD Split Agents

Main = dispatcher (plan/brief/verify, never edits tests/impl). Slices SERIAL; next slice → SendMessage same pair (model change → fresh agent). Opus step = main loop if opus, else Agent with the named prefix (`agent-model-ask.sh` forces opus).
S. SDD first, ALWAYS opus (`[sdd] …`). Spec = goal, scope/non-goals, interface, behaviors + edge cases, acceptance criteria. Repo has spec dir (`docs/specs/`, `specs/`…) → add spec file per its pattern; none → chat only. Logic not settled by code/ticket → ASK user, one logic per question, never guess. Then fresh Agent `[sdd] spec review` checks spec vs code + ticket (gaps, contradictions, untestable criteria); Codex available (CLAUDE.md Codex offload) → round 1 = `[sdd]` ∥ Codex `ask` (same brief), wait both, merge → fix, re-review changed parts till clean (rounds 2-3 = Codex alone; `[sdd]` if changed part risky or Codex unavailable/failed; ≤3 rounds; cap + findings open → STOP, ASK user) → step 0, no approval wait.
0. `opus` designs (`[opus] …`), `sonnet` executes. Behavior slices from spec acceptance criteria, simplest first, each with case list (input → expected, edges) by `opus`; show plan → dispatch, no wait. Tester + coder = `sonnet`. Brief: spec + cases + rules.
1. `tdd-tester` (spec + interface + opus case list) → Codex drafts tests (read-only `codex exec`; unavailable → tester writes; `agents/tdd-tester.md`), tester reviews + writes → RED, right reason.
2. Heavy logic/business → `opus` checks test diff (`[opus] test check`): all cases, real asserts; gap → SendMessage tester, 2nd fail → fresh `tdd-tester` with `model: "opus"`. Then `git status` tests → `git hash-object`.
3. `opus` implementation plan for the slice (`[opus] plan`: files, functions, minimal approach, edge handling) → `tdd-coder` (spec + test paths + plan) → GREEN → refactor. Spawn with `model: "sonnet"` (user names a model → `[model:user] `, Subagent Model).
4. Main: hashes unchanged (else reject, redo) + rerun the slice's test files (path args). Full suite → commit/push flow only (CLAUDE.md Heavy Run Queue).
Roles enforced `tdd-role-guard.sh`.
