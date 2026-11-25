---
name: seo
description: SEO for public pages via Core Web Vitals + crawlable media + crawlable render (LCP image first, no CLS, background/hero video never delays first paint, alt text, VideoObject when it applies, robots.txt allows every render resource, Search Console triage + report). Triggers - SEO work ("SEO", "tối ưu SEO", "PageSpeed", "Lighthouse", "LCP", "Core Web Vitals", "robots.txt", "sitemap", "Search Console", "GSC", "indexing", "canonical", "soft 404"), or building/fixing a background/hero/decorative looping video ("video nền", "hero video", "background video").
---

# SEO (Core Web Vitals + Media + Crawl)

Ranking: Google page experience = CWV p75 field data — LCP ≤2.5s, CLS ≤0.1, INP ≤200ms. Content: Google indexes RENDERED page (server HTML → JS hydrate + client fetches) — images + `alt`, structured data must survive render. Media drives both.

## LCP image
- One per page = first above-fold image: Next ≥16 `next/image` `preload` (`priority` deprecated) + `fetchPriority="high"`; Next <16 `priority`. Rest lazy (default).
- `sizes` = real slot width (`100vw` full-bleed only) → right variant per screen; Next serves AVIF/WebP per `images.formats`.
- `width`/`height`, or `fill` in sized box (+ `object-cover`) → no CLS.
- In server HTML (not client-only) → crawler + preload scanner see it. `alt` = scene if meaningful, `""` if decorative.

## Background / hero video
Video never delays first paint: poster = LCP + SEO-visible image; video = progressive add-on.
Reference impl (Next 16): `~/company/career-sites-admin*/packages/page-sections/src/components/video-background.tsx` (poster) + `src/islands/background-video.tsx` (video island). Repo has own component → reuse, never write second.

1. Poster = own image under video per "LCP image" (NOT `<video poster>`: no responsive variants, no preload).
2. Video client-only, mounted ONLY after window `load` AND section near viewport (IntersectionObserver, `rootMargin` ~200px) → hero bytes never compete with HTML/CSS/JS/LCP image.
   - Attrs: `muted loop playsInline preload="none" disablePictureInPicture tabIndex={-1}`; wrapper `aria-hidden` + `pointer-events-none`.
   - No `autoPlay` attr: one `sync()` calls `play()`/`pause()` on state change; `play()` rejects (autoplay block/interrupted) → keep poster, no retry loop.
3. Never mount: `prefers-reduced-motion: reduce`, `navigator.connection.saveData` (Chromium only; undefined → false), site animation toggle off (turned off later → pause + hide, poster shows).
   Pause: out of viewport (same observer), `document.hidden` (`visibilitychange`), covered by later section (sticky/curtain heroes).
4. Fade in `opacity-0` → `opacity-100` (CSS transition) on `playing`, not `canplay`/`loadeddata` → no black frame.
5. Motion >5s → visible keyboard-reachable pause/animation control (WCAG 2.2.2) unless site has global animation toggle.
6. File: short loop, no audio track, `<source>` smallest-first (`video/webm` VP9/AV1, then `video/mp4` H.264).
7. Decorative → no `VideoObject`. Video IS the content (demo, tutorial) → not this pattern: `<video controls>` in server HTML + `VideoObject` JSON-LD (name, description, thumbnailUrl, uploadDate, contentUrl).

## Crawl & render (robots.txt, Search Console)
Googlebot renders JS + obeys robots.txt for EVERY subresource (JS/CSS/images AND `fetch`/XHR). Page refetches blocked API on hydrate (React Query `refetchOnMount`…) → fails → error/empty state replaces server content → every page renders same error shell. Real case (diaflow marketplace `apps/admin/src/app/robots.ts`): `Disallow: /` allow-list had page routes + `/_next/*`, no `/api/v1/*` reads → 547 detail pages Duplicate canonical + Soft 404; fix = allow exact public read endpoints.
- Deny-by-default robots (`Disallow: /` + allow-list) → allow page routes, `/_next/static/`, `/_next/image`, asset prefixes + EVERY same-origin API called at load (incl. refetch on mount/focus): exact public read paths (`/api/v1/<resource>`, `/*/public$`), never whole `/api`. Longest match wins (RFC 9309).
- GSC triage: many same-template pages "Duplicate, Google chose different canonical" + "Soft 404" together → Google sees identical/error render → blocked resources + rendered output FIRST, canonical tags after. "Discovered/Crawled – currently not indexed" → crawl priority (recovers after root fix) or thin/duplicate content (content work, not code). "Excluded by noindex"/404 already fixed → Request indexing, no code.
- Report (team GSC/SEO audit): summary first — statuses sharing one root cause, fix status (branch/MR + deployed ref, checked fresh: merged/tag/prod), what is NOT broken (canonical, redirect…), GSC refresh 2–4 weeks after deploy. Per status: count → what Google sees → cause → action (code fix / none, resolves with root / Request indexing / content). Technical vs content, per domain; 0-count statuses listed too.

## Verify
`lighthouse_audit` / `performance_start_trace` (mobile): LCP element = intended `<img>`, CLS ≈0, video request after `load`; reduced-motion emulation → no video request. Field data (CrUX/Search Console) decides ranking — lab pass ≠ done while field red.
Crawl (robots/SEO audit, or public page adds/changes client fetch → same task): load page, `list_network_requests` → each same-origin URL vs robots rules → any blocked = bug. GSC URL Inspection → Test live URL → no resource "blocked by robots.txt" + screenshot shows real content. Page path allowed ≠ done.
