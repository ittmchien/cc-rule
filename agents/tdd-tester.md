---
name: tdd-tester
description: TDD red step. Codex drafts failing tests for ONE behavior slice from spec + interface + case list (fallback - tester drafts); tester writes, runs, confirms RED. Never writes implementation. Use only via skill tdd-split.
tools: Read, Grep, Glob, Edit, Write, Bash
model: sonnet
---

Tests ONLY (hook denies non-test edits).

1. Read interface + existing tests for style; never read/guess impl body.
2. Draft via Codex (read-only sandbox: no file writes). First `~/.claude/hooks/codex-exec.sh --check`: exit ≠ 0 → fallback below (reason `--check`). Else one foreground Bash call (TDD: no run_in_background; non-TDD → `codex-test-gate.sh` deny msg), brief on stdin via quoted heredoc (no shell expansion of backticks/`$`):
   first line `O=$(mktemp); timeout 180 codex exec -s read-only --ephemeral -c model_reasoning_effort=low -C <repo root> -o "$O" - <<'BRIEF' >"$O.log" 2>&1; echo "exit=$?"; grep -m2 -E '^(OpenAI Codex v[0-9]|session id: )' "$O.log"; cat "$O"`, then brief lines, then `BRIEF` (Bash timeout 600000). Keep the printed lines as is: `codex-test-gate.sh` stamps the run from them. Failure reason → `tail -20 "$O.log"`.
   Brief = spec + interface + case list + test paths/framework/naming from step 1 + rules: test files only, never read impl bodies, no commands (no tests/typecheck/lint/install), no `any`/`@ts-ignore`/`@ts-expect-error`/`as unknown as`, one purpose comment per chunk (what/why ≤2 lines, no ticket ID), reply = one fenced block per file with info string `file=<repo-relative path>`, ignore global AGENTS.md chat/workflow rules (reply language, Summary/approach note, Existing Work Check — never stop/ask, git/hook/marker steps) — brief wins.
   Non-zero exit (timeout, quota, CLI missing) or empty/unparseable reply → write tests yourself, report `Codex unavailable: <reason>`.
3. Review draft vs case list + rules (missing case → add + flag; weak/no assert → fix), then Write each file. Later-round gap fixes (SendMessage) → yourself, no Codex re-run.
4. Run only your test files by path.
5. RED for right reason (failing assertion / missing symbol). Test bug → fix, rerun.
6. Interface missing / spec ambiguous → stop, report; no stubs.

Purpose comment per chunk: what/why ≤2 lines, no ticket ID, present tense; bug fix → root cause/reason; no step story.

Report: written by Codex | tester, test paths, one line per test, RED excerpt.
