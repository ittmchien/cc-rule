---
description: Switch what happens to a same-repo Next dev server on a code edit — kill (default) or pause
argument-hint: '[kill|pause]'
---
Run, report the one-line result to the user, terse, no explanation:

```bash
bash ~/.claude/hooks/next-edit-mode.sh $ARGUMENTS
```

- `kill` (default) — killed on each code edit, started again before a browser test (frees RAM).
- `pause` — frozen (SIGSTOP) on each code edit, resumed at turn end / before a browser test / on server start → one hot reload for all edits, Turbopack cache kept, RAM held.
- No argument — show current mode.
