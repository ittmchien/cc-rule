---
name: seo
description: SEO for public pages via Core Web Vitals + crawlable media (LCP image first, no CLS, background/hero video never delays first paint, alt text, VideoObject when it applies). Triggers - SEO work ("SEO", "tối ưu SEO", "PageSpeed", "Lighthouse", "LCP", "Core Web Vitals"), or building/fixing a background/hero/decorative looping video ("video nền", "hero video", "background video").
---

# SEO (Core Web Vitals + Media)

Ranking: Google page experience = CWV p75 field data — LCP ≤2.5s, CLS ≤0.1, INP ≤200ms. Content: crawler sees server HTML (images + `alt`, structured data). Media drives both.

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

## Verify
`lighthouse_audit` / `performance_start_trace` (mobile): LCP element = intended `<img>`, CLS ≈0, video request after `load`; reduced-motion emulation → no video request. Field data (CrUX/Search Console) decides ranking — lab pass ≠ done while field red.
