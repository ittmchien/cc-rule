---
description: Set the usage-gate threshold (% of 5h/7d quota where it asks first) — live, no restart
argument-hint: '[50-100|reset]'
---
Run as ONE bare Bash call (usage gate lets exactly this through), relay its one-line output, no explanation:

```bash
bash ~/.claude/hooks/usage-limit-set.sh $ARGUMENTS
```

- `<pct>` (50-100) — ask continue + arm auto-resume at ≥pct; `100` = only hard stop.
- `reset` — default 99%.
- none — show current.
