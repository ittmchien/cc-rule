#!/bin/bash
# UserPromptSubmit: prompt has image / Figma link / prototype → inject CLAUDE.md "Design Reference" reminder.
# ponytail: keyword heuristic; bug screenshots match too — reminder asks the model to self-assess.
set -u
export LC_ALL=en_US.UTF-8
TEXT=$(jq -r '.prompt // empty' 2>/dev/null)
[ -n "$TEXT" ] || exit 0

REF_RE='\[Image #[0-9]+\]|figma\.com/|\.(png|jpe?g|webp|gif|heic)([^a-z]|$)|prototype|mock-?up|wireframe'
printf '%s' "$TEXT" | grep -qiE "$REF_RE" || exit 0

# explicit copy ask → match reference; otherwise layout only
COPY_RE='giống hệt|y hệt|y chang|giống y|làm giống|giống (ảnh|hình|figma|design|prototype)|đúng như (ảnh|hình|figma|design)|pixel[- ]?perfect|match exactly|exactly like'
if printf '%s' "$TEXT" | grep -qiE "$COPY_RE"; then
  MSG='Design Reference (CLAUDE.md): user asked to COPY the image/Figma/prototype → match its colors/border/radius/spacing/typography; reuse repo components/tokens that render identically.'
else
  MSG='Design Reference (CLAUDE.md): image/Figma/prototype in prompt. Design ref (not bug screenshot) → LAYOUT only (placement, order, grouping, hierarchy); color/border/radius/shadow/typography/spacing/components → repo design system (docs/standards, tokens, packages/ui-*) if any. Ref style clearly differs → ASK before UI edits: "làm giống ảnh hay theo design system?" (AskUserQuestion, design system = Recommended). No design system → follow ref.'
fi
jq -cn --arg c "$MSG" '{hookSpecificOutput:{hookEventName:"UserPromptSubmit",additionalContext:$c}}'
