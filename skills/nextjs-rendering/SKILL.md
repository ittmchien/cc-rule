---
name: nextjs-rendering
description: Next.js App Router rendering + caching strategy (slow build from prerender, ISR vs SSR + data cache vs CDN cache vs Cache Components/PPR vs CSR vs static export, build speed-ups, revalidateTag/revalidatePath, multi-pod cache, CDN, warm-up). Triggers - "ISR", "SSG", "SSR", "PPR", "incremental static", "build lâu/chậm" on a Next app, "generateStaticParams", "revalidate", "revalidateTag", "render lúc build", "static vs dynamic", "cache trang", "cache handler", "use cache", "x-nextjs-cache".
---

# Next.js Rendering & Caching (App Router)

Goal: pick per route WHEN HTML is rendered (build / first visit / every request / browser) and WHERE it is cached (Next cache / data cache / CDN). Audit → measure → offer options → user picks. Change nothing before the pick.

## 1. Audit (report `file:line`)
- `output` in `next.config` FIRST: `'export'` → static site only, no ISR/proxy/revalidate/route handlers → options limited to 1/7/8.
- Next version + `cacheComponents` in `next.config` → which caching model applies (§5).
- Per route: `revalidate` export, `fetch(..., { next: { revalidate, tags } })`, `unstable_cache`, `'use cache'` + `cacheLife`/`cacheTag`, `dynamic` export. Lowest `revalidate` among a route's fetches = route interval.
- Every `generateStaticParams` incl. PARENT layouts: `[locale]/layout.tsx` returning all locales → every non-slug page × every locale prerendered. Prerender count = product of all segment params.
- `dynamicParams` per dynamic segment (`false` → unlisted slugs 404).
- Silent dynamic opt-outs: `cookies()`, `headers()`, `searchParams`, `draftMode()`, `fetch` `no-store` / `revalidate: 0`, `dynamic = 'force-dynamic'`; i18n lib reading headers (next-intl without `setRequestLocale`).
- Other build-time BE callers: `generateMetadata`, `sitemap.ts`, `robots.ts`, `opengraph-image`, static route handlers.
- Same data fetched twice (page + `generateMetadata`) without React `cache()` / fetch memo → double BE calls.
- On-demand route (`api/revalidate`): secret check? which tags/paths? called by BE/admin on every content change?
- Deploy: `output: 'standalone'`, pod count, CDN/reverse proxy in front, read-only root FS (disk cache writes — unverified per platform, check). Unknown → ask DevOps, never assume.

## 2. Measure before blaming
- `next build` route table (static / SSG / dynamic symbols) + page count; per-route time = timing log around BE fetch during build; `next build --debug-build-paths=<pattern>` (recent versions; check `next build -h`) builds only matching routes to isolate.
- Runtime: `x-nextjs-cache` = `HIT` / `STALE` / `MISS` / `REVALIDATED`; `Cache-Control` header per route.
- Slow-build cause = guess until build log proves it (BE latency vs page count vs compile).

## 3. Options (offer the fitting ones, recommend one)
| # | Option | Build cost | Request cost | Freshness | Fits |
|---|---|---|---|---|---|
| 1 | Full SSG (prerender all) | High: pages × locales × BE | Lowest | Rebuild / ISR | Few pages, rare change |
| 2 | ISR, partial prerender (hot set only) | Low | Cold first hit per path/pod/deploy | `revalidate` + tags | Public SEO content from BE (default pick) |
| 3 | ISR, nothing prerendered (`[]` everywhere) | ~Compile only, no BE at build | Every page cold once | same | Huge path count, build must not need BE |
| 4 | Dynamic SSR + data cache (`force-dynamic` page, cached fetch / `unstable_cache` / `'use cache'` on data) | Compile only | Render every request (CPU), BE once per interval | Data cache interval/tags | Per-request variation (geo, A/B, filters) but shared data |
| 5 | SSR/ISR + CDN or reverse-proxy cache (`s-maxage`, `stale-while-revalidate`) | Any | Edge HIT, app idle | TTL; on-demand needs CDN purge | High traffic, CDN already present (infra → DevOps) |
| 6 | Cache Components / PPR (`cacheComponents: true`) | Static shells (≥1 param per dynamic route) | Shell instant, dynamic holes stream | `cacheLife` + `cacheTag` per component | Mixed static + personalized on one page; Next 16 direction; migration cost |
| 7 | CSR island (client fetch, React Query) | None for that part | Browser fetch | Live | Non-SEO, per-user widgets only (crawlers + robots: skill `seo`) |
| 8 | Static export (`output: 'export'`) | Highest, full rebuild per content change | Zero server | Rebuild | Small fully static site; no ISR/SSR/route handlers |

Mix per route: listing = 2 (time + tag), detail = 2/3 (tag on edit), search with `searchParams` = 4, account pages = 4/7.

### Keep SSG but build faster (combine with any)
- Batch BE: one list call returning full data instead of N detail calls; share via React `cache()`/fetch memo across page + `generateMetadata`.
- Prerender fewer combos: default locale + hot set only, rest on first visit.
- Concurrency: `experimental.cpus` (default CPU−1), `experimental.staticGenerationMaxConcurrency` (default 8 pages per worker) — raise only if BE handles the load (rate limit, 429s).
- `experimental.staticGenerationRetryCount` for flaky BE at build (masks, doesn't fix).
- Persist `.next/cache` between CI builds (official CI build-caching guide); CI file → core.md CI/CD (ASK first).
- `next build --experimental-build-mode=compile` then `=generate` (experimental): compile without BE, prerender later where BE reachable. Experimental → label it, not default.

## 4. ISR mechanics (explain in this order — users often invert it)
1. First visit to unrendered path → server renders NOW (calls BE) → cached.
2. Later visits → HIT, static speed.
3. Past `revalidate` → visitor gets STALE instantly; background re-render swaps cache.
4. `revalidateTag`/`revalidatePath` → marks stale; re-render fires on NEXT request to that page, not at call time.

`generateStaticParams` must return an array (`[]` = all on first visit); missing on dynamic segment = fully dynamic. Alternative: `export const dynamic = 'force-static'`.

## 5. Version gotchas
- `cacheComponents: true` → `generateStaticParams` returning `[]` ERRORS (`empty-generate-static-params`); `dynamicParams` unavailable; request APIs must sit inside `<Suspense>`.
- `revalidateTag(tag)` without 2nd arg = deprecated, acts `{ expire: 0 }` (next request blocks). Use `revalidateTag(tag, 'max')` (stale-while-revalidate). Server Action read-your-own-writes → `updateTag` (Server Action only).
- Proxy/middleware does NOT run for on-demand ISR → `revalidatePath` needs real path per locale (`/vi/jobs/abc`).

## 6. Production risks (any cached option)
- Cold first hit per path × deploy × pod → hot-set prerender or post-deploy warm-up from sitemap (throttled, all locales).
- Multi-pod: default cache per instance; `revalidateTag` clears only the pod that got the call → shared `cacheHandler` (Redis) + `cacheMaxMemorySize: 0`; `cacheHandlers` with `updateTags`/`refreshTags` for `'use cache'`; same build ID across pods (`generateBuildId` when rebuilding per stage).
- CDN: `revalidateTag` does NOT purge CDN → purge HTML + RSC variants alongside, or don't CDN-cache HTML.
- Swallowed BE errors get CACHED: returning `[]`/empty/`notFound()` on 5xx → broken page served whole interval. BE 5xx/timeout → throw (last good page kept, retry 3–30s); `notFound()` only on real 404.
- Unbounded paths (bots, random slugs) → render + BE + cache bloat. Validate slug shape before BE; closed set → `dynamicParams = false`.
- Short `revalidate` × pages × locales = constant BE load → long interval + on-demand tags.
- Personalized data never inside a shared cached page/component → option 4/6/7.

## Verify after change
Build log: route table + build time before/after. `next start`: first request `MISS` → second `HIT`; call revalidate → next request `STALE`/`REVALIDATED` then fresh; >1 pod → hit each pod after revalidate; `Cache-Control` matches intended CDN behavior.
