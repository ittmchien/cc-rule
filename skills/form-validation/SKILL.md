---
name: form-validation
description: Form + user-input validation checklist (react-hook-form + zod 3/4, antd Form rules, server action / API route / DTO validation, FE↔BE rule parity, dependent fields, uploads, edit-form legacy data, error UX + i18n). Use when building or changing a form/field/user input, and in commit-flow review whenever the diff touches one. Triggers - "form", "field", "input", "validation", "validate", "zod", "schema", "react-hook-form", "useForm", "Form.Item", "upload", "nhập liệu", "kiểm tra dữ liệu".
---

# Form & Input Validation

Applies when diff touches: `<form>`/inputs, UI-lib inputs (Input/Select/DatePicker/Upload), react-hook-form (`useForm`/`register`/`Controller`/`useFieldArray`), antd `Form.Item rules`, zod/yup schema, server action / route handler / BE DTO reading input, URL params used as input, file upload.

Read first: repo's form pattern (schema location, resolver, error component, message i18n), installed zod major (3 vs 4 — APIs differ), BE contract for the fields (DTO, API docs, DB limits).

## 1. One rule set, every layer in sync
- Field added/renamed/removed → schema + `defaultValues` + UI + submit payload + BE DTO/API all updated. Missing one = Correctness.
- Rules match BE/DB (required, max length, enum, range, format): FE looser → late server error; stricter → valid data blocked. Mismatch = finding, cite BE source.
- Shared schema FE + server when same codebase; else mirror BE limits explicitly.

## 2. Trust boundary
- Client validation = UX only. BE/server action in SAME repo/diff → must parse input (zod `safeParse`, class-validator DTO) → missing = Security. FE-only repo → cite the API contract; no finding for code not in the diff.
- Never trust hidden/disabled fields, ids, prices, roles from client.
- Upload: type by file signature (not only name/MIME), size, count; also server-side when BE in repo; close/unmount aborts upload; submit locked while upload in flight.
- Rich text/HTML: sanitize at render with repo sanitizer (fe-review §5); also on save when BE stores it.

## 3. Per-field rules
- Required string: whitespace-only rejected — zod `.trim().min(1)`; antd `{ required: true, whitespace: true }`.
- Optional string: `""` ≠ absent → normalize to what API expects; `z.string().optional()` still accepts `""`.
- Max length = BE/DB limit on every free-text field.
- Format: email/url/phone via library validator matching installed zod major; regex anchored `^…$`.
- Number: `z.coerce.number()` turns `""` into `0` (passes or gives "too small", never "required") → map `""` to `undefined` first, or `valueAsNumber` + NaN check; then min/max, integer, decimals.
- Date: valid date, ranges (start ≤ end), date-only vs datetime + timezone (fe-review §6).
- Select/enum: constrained set — `z.enum` (zod 4 merged `nativeEnum` into it).
- Dynamic list (`useFieldArray`): min/max items, per-item schema, uniqueness if required.
- Cross-field (confirm password, ranges, conditional required) → `refine`/`superRefine` with `path` on the right field.
- Dependent fields: parent change (type/provider/mode) clears dependents or keeps them on purpose — stale values never submitted; hidden branch neither validated nor submitted (`discriminatedUnion`/`superRefine`).

## 4. Edit forms + legacy data
- `defaultValues` from API match schema shape (`null`/`undefined`/`""`); `reset(data)` when data arrives.
- New stricter rule vs existing records: user can still open + save other fields unless BE also rejects → else flag (core.md backward-compat).
- PATCH sends only intended fields; untouched fields not overwritten with empty.

## 5. Error UX
- Every rule has visible per-field message via repo component; messages via i18n keys in ALL locales (zod messages too).
- Server errors mapped to fields (`setError`) or form-level message; BE refusal codes → fe-review §3.
- Submit guarded while submitting (no double submit); validation `mode` like sibling forms.
- RHF focuses first error by default (`shouldFocusError`) → custom `Controller` inputs must forward `field.ref`; `aria-invalid` + `aria-describedby`; `noValidate` when schema owns validation.

## 6. Tests
Non-trivial schema (cross-field, conditional, coercion) → schema unit test with boundary cases (CLAUDE.md test-writing route). Form fix browser re-test = main loop (core.md Completion Check): empty, whitespace, max+1, invalid format, boundary valid, edit existing record, server error.

## Review output
Missing/wrong rule, FE↔BE mismatch, stale dependent value, legacy-data break → Correctness / Data/compat; unchecked boundary/upload, unsanitized HTML → Security; hardcoded messages → i18n.
