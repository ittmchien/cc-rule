---
description: Switch what happens to a same-repo Next dev server on a code edit — kill (default) or pause
argument-hint: '[kill|pause]'
---
Run this and report the one-line result back to the user, terse, no extra explanation:

```bash
bash ~/.claude/hooks/next-edit-mode.sh $ARGUMENTS
```

- `kill` (default) — the server is killed on each code edit and started again before a browser test (frees RAM).
- `pause` — the server is frozen (SIGSTOP) on each code edit and resumed at turn end / before a browser test / on server start → one hot reload with every edit, Turbopack cache kept, RAM still held.
- No argument — show the current mode.
