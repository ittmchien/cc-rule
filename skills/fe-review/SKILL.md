---
name: fe-review
description: Frontend review checklist (auth/route guards + redirects, session/401, workspace switch, permissions, data-fetch states, error codes + toasts, autosave, races, URL state, client security, hydration, dates/timezones, dark mode, a11y, mocks). Used by commit-flow review whenever the diff touches FE code; also when building a page/screen/flow. Triggers - "review FE", "frontend review", "guard", "redirect", "protected route", "proxy", "middleware", "loading state", "empty state", "hydration", "autosave", "workspace switch".
---

# Frontend Review Checklist

Run only sections the diff touches (route/page/layout/proxy → §1-§2; query/mutation/store → §3; markup → §5-§7…). Finding = `file:line — issue — fix`, under commit-flow groups (Correctness · Security · Data/compat · Performance · i18n · UI conformance). Read repo's existing pattern first (guard, query client, error notifier, toast, sanitizer, mock) → deviation = finding. Covered elsewhere (not repeated): core.md Code Quality (silent catch, effect deps, API in loop, impact on callers), forms → skill `form-validation`, images/alt/SEO → skill `seo`, rendering/cache → skill `nextjs-rendering`, UI tokens/components → commit-flow UI conformance.

## 1. Auth, session, guards
- New/renamed route classified: public / auth-only (login, register, forgot) / protected / role-gated, and wired like siblings: Next 16 `proxy.ts` (older: `middleware.ts` — check it IS the auth guard, not a BE proxy), layout guard, router `beforeLoad`, expo-router layout `<Redirect>`. Missing = Security.
- Logged out → protected: redirect to login with return path; after login → return path, else home.
- Logged in → login/register/forgot: redirect home. Reset/verify links with token still work if product expects.
- Return path: reuse repo helper (e.g. `safeNextHref`); else resolve `new URL(p, origin)` and compare origin — prefix checks miss `\`, encoded slashes, dot segments → open redirect.
- No flash of protected content; "session loading" ≠ "logged out" (no redirect while resolving → login loop).
- Multi-step gates (MFA, workspace select, profile, onboarding, plan) run in sibling order; new route declares which gates apply.
- Logout clears tokens, query cache, stores, persisted state; back button shows no private page.
- 401 → one refresh (concurrent requests queued) → fail → logout + redirect once. Calls that skip the central interceptor (raw `fetch`, SSE, upload XHR, autosave, server-side clients) still reach the session-expiry path.
- OAuth/popup callbacks: check `state`, handle provider error/decline/closed popup, no-op after caller unmounted, failure lands on a page (not raw JSON).
- Hidden button ≠ permission; direct URL to forbidden page → 403/redirect state, not crash.

## 2. Routing + URL state
- Shareable/back-able filters/tabs/pagination live in URL, restored on refresh; serialized in the shape the API expects (repeated key vs comma).
- Filter change → page 1; out-of-range page (incl. after deleting last row) → clamp once to last page; unknown id → not-found state.
- Deep link + hard refresh work on new routes (SPA fallback, RN linking config); deep-link/push payloads allowlisted before navigating.
- Dirty form → block route change like siblings (router blocker).
- Modal/drawer: closes on route change, focus returns to trigger, reopening starts fresh unless draft kept on purpose.

## 3. Data, mutations, errors
- Async view has loading, empty, error (+retry) states.
- Mutation success → invalidate/update every query showing that data (list, detail, counters); optimistic update rolls back on error.
- Follow-ups (navigate, close dialog, clear input) only after success; on error user input kept.
- Errors through repo's global notifier (e.g. `setApiErrorNotifier`) — no extra local toast (duplicates on retry); retry skips non-retryable 4xx; success feedback matches siblings.
- Documented BE refusal codes (409xxx/422/429) → own i18n message each; 429 honors `Retry-After`; unknown code → generic message.
- Races: stale response can't overwrite newer (query key holds all params; abort/ignore on change/unmount); double click guarded.
- Workspace/account switch clears or re-keys EVERY scoped cache: query keys AND module-level caches, stores, presign/token caches, WebView, persisted settings.
- Autosave: one save in flight; edits made during it kept and saved next; failure surfaced; import/navigation wait for pending save.
- Values read from localStorage/sessionStorage/AsyncStorage shape-checked; corrupt → default, never crash.
- Polling/intervals stop when hidden/unmounted.

## 4. SSR / hydration
- Client components still render on the server → browser-only reads (`window`, storage, `Date.now()`, random, locale formatting) only after mount (`useEffect`/mount gate) or `dynamic(..., { ssr: false })`.
- Server components don't import client-only libs.

## 5. Client security
- HTML from user/API rendered only through repo sanitizer (e.g. DOMPurify) at render.
- `target="_blank"` → `rel="noopener noreferrer"`; user URLs scheme-checked (`javascript:`).
- Tokens stored per repo pattern; never logged; no PII in analytics/console.
- `postMessage` listeners check `origin`.
- Dev/debug routes gated like siblings (`__DEV__`, test mode).
- New external origin (font, upload host, iframe, blob) → CSP must allow it; CSP lives in infra files (e.g. `docker/entrypoint.sh`) → flag + ASK (core.md CI/CD), never edit.

## 6. UI states + layout
- Long/translated strings wrap or truncate; zero/one/many items.
- Breakpoints like siblings; no horizontal scroll; RN safe area + keyboard avoiding.
- New colors/surfaces checked in dark mode (tokens with dark variants).
- Date-only values never through `new Date()`/UTC (calendar day stable in every timezone); business timezone explicit; dates/numbers/currency via repo formatter.

## 7. Accessibility
- Interactive = `button`/`a`; no nested interactive (button in button/link, clickable row holding buttons); icon-only → `aria-label`.
- Keyboard: tab order, Enter/Escape, focus trap in modal, visible focus.

## 8. Performance
- Stable list keys (not index when reorderable); big lists virtualized.
- Collections sized by realistic max N; repeated requests handled per trigger (core.md Code Quality).
- Heavy libs imported narrowly / lazy-loaded.

## 9. Behavior kept
- Analytics events, feature flags, query params, old URLs (redirect on rename) survive refactors.
- Repo with an api-client mock: mock mirrors the real API rule + refusal code for each changed endpoint.

## Verify (main loop, not the read-only reviewer)
Guard/flow fix → `browser-tester`: logged out → protected URL (redirect + return), logged in → login URL (home), logout → back, expired session → 401 path, forbidden role → direct URL, workspace switch → no old data.
