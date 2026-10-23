---
description: Toggle a cc-statusline section, or set a numeric interval — no restart needed
argument-hint: '[folder|git|funny|jokeapi|model|context|session|rolling|ratelimits|tokens|cacheTtlMs|jokeTtlMs|jokeRotateMs] [on|off|<number>]'
---
Run, report the one-line result to the user, terse, no explanation:

```bash
bash ~/.claude/cc-statusline/toggle.sh $ARGUMENTS
```

Boolean keys (on/off; no value = flip):
- `folder` — 📁 cwd path
- `git` — branch name (gitmoji-by-prefix icon)
- `funny` — joke line (local list + JokeAPI, alternating)
- `jokeapi` — JokeAPI half of the rotation (off = local jokes only, no network)
- `model` — ◆ model name
- `context` — 🧠 context-window usage bar
- `session` — 💰 current-session cost
- `rolling` — 7d / 30d rolling cost totals
- `ratelimits` — 5h / 7d rate-limit bars
- `tokens` — 🪙 token counts next to session / 7d / 30d costs

Numeric keys (ms):
- `cacheTtlMs` — 7d/30d cost scan cache (default 30000)
- `jokeTtlMs` — JokeAPI batch cache before refetch (default 900000)
- `jokeRotateMs` — joke line change / source alternation interval (default 30000)

Usage: `/sl funny` (flip), `/sl funny off`, `/sl jokeRotateMs 60000`.
