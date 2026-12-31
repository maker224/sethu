# Sethu Website

Official Sethu product homepage, download hub, quick-start docs, and hosted privacy policy.

Built with **Vite + React + TypeScript**, shipped as a fully static bundle (`dist/`) with zero external
scripts, fonts, analytics, cookies, or third-party requests. The only network call made at runtime is a
same-origin fetch of `/release-manifest.json`.

## Routes

| Route | Page |
|---|---|
| `/` | Landing page: hero with OS-aware download CTA, interactive Spatial Bridge preview, feature bento grid, security architecture, downloads + SHA-256 verification |
| `/downloads` | Download hub rendered from `release-manifest.json` with copyable SHA-256 checksums and verification commands |
| `/docs` | Quick start (6-digit pairing), permissions overview, Tailscale / self-hosted `sethu-relay.py`, troubleshooting |
| `/privacy` | Hosted Privacy Policy rendered directly from the repo-root `PRIVACY_POLICY.md` (with generated TOC) |

Every route is emitted as a real static HTML entry (`privacy/index.html`, `docs/index.html`,
`downloads/index.html`) plus a `404.html` fallback, so deep links work on GitHub Pages and Cloudflare
Pages without server-side rendering.

## Local development

```bash
cd website
npm ci
npm run dev        # http://localhost:5173
npm run build      # type-check + production build to website/dist
npm run preview    # preview built site
npm run typecheck
```

For a GitHub Pages project site the base path is `/sethu/`:

```bash
VITE_BASE=/sethu/ npm run build
```

`VITE_BASE` is optional for local dev and defaults to `/` (Cloudflare Pages / custom domain).
`VITE_SITE_URL` sets canonical/Open Graph URLs (defaults to `https://maker224.github.io/sethu`).

## Release manifest

`/downloads` and the landing-page download section read `website/release-manifest.json` at build
time (bundled fallback) and fetch the same file at runtime from the site root. Run the sync script to
refresh it from the latest stable GitHub Release (`vX.Y.Z`):

```bash
npm run sync:release
```

Resolution order:

1. A `release-manifest.json` asset attached to the latest stable GitHub release.
2. A manifest assembled from the release's `SHA256SUMS*.txt` plus its asset list (used for older
   releases such as `v1.3.3`, which predates the manifest pipeline).

The script never fails a build: if GitHub is unreachable it keeps the bundled manifest and exits 0.
If GitHub Actions is deploying the site, the workflow runs this script automatically so a fresh
release is reflected on the next deployment (push to `main`, release published, or manual dispatch).

Manifest shape (see `release-manifest.json`):

```jsonc
{
  "schemaVersion": 1,
  "version": "1.3.3",
  "build": 40,
  "androidVersionCode": 40,
  "tag": "v1.3.3",
  "releaseDate": "2026-12-31",
  "artifacts": {
    "macos": { "dmg": { "name": "…", "url": "…", "sha256": "…", "size": 0 } },
    "windows": { "setupExe": { "…": "…" }, "msi": { "…": "…" }, "previewExe": { "…": "…" } },
    "android": { "apk": { "…": "…" }, "aab": { "…": "…" } }
  }
}
```

The site normalizes and validates manifests (`src/data/manifest.ts`): only `https://` artifact URLs
with a 64-character SHA-256 digest and finite byte size are accepted. Missing artifact keys are simply
omitted (for example `v1.3.3` only ships a macOS DMG, Windows Setup EXE + preview EXE, and Android APK).

## Deployment

### GitHub Pages (automatic)

`.github/workflows/pages.yml` builds and deploys `/website` on:

- push to `main` touching `website/**` or the workflow
- a published GitHub Release
- manual `workflow_dispatch`

It uses `actions/configure-pages`, `actions/upload-pages-artifact`, and `actions/deploy-pages` with
`pages: write` / `id-token: write`. The workflow sets `VITE_BASE` and `VITE_SITE_URL` from
`actions/configure-pages` outputs, so it works for both project sites (`/sethu/`) and custom domains.
One-time setup: in **Settings → Pages**, set **Source** to **GitHub Actions** (the workflow uses the
default `GITHUB_TOKEN`, which cannot enable Pages on its own). After that, pushes to `main` deploy
automatically.

Expected URLs:

- https://maker224.github.io/sethu/
- https://maker224.github.io/sethu/downloads/
- https://maker224.github.io/sethu/docs/
- https://maker224.github.io/sethu/privacy/

### Cloudflare Pages

- Framework preset: **None** (or Vite)
- Root directory: `website`
- Build command: `npm run build` (or `npm run sync:release && npm run build` to pull the latest release)
- Output directory: `dist`
- Environment variables: `VITE_BASE=/` (default), optional `VITE_SITE_URL=https://your-domain`

`public/_headers` adds security headers (CSP allowing only same-origin scripts/styles/connections,
`X-Frame-Options: DENY`, strict referrer policy, permissions policy, immutable asset caching).
Cloudflare Pages serves `_headers` from the output directory; GitHub Pages ignores it harmlessly.

## Privacy of the website itself

- No Google Analytics, PostHog, Sentry, ad pixels, social embeds, cookie banners, or remote fonts.
- All icons, illustrations, and animations are inline SVG/CSS served from the site.
- The Privacy Policy page imports the repo-root `PRIVACY_POLICY.md?raw` at build time, so the site
  always renders the canonical file from the repository root.
- `npm run build` emits static HTML, CSS, JS, `release-manifest.json`, `favicon.svg`,
  `sethu-icon.png`, `og-image.png`, and `robots.txt`.

## Verification

Checked locally before launch:

- `npm run build` (includes `tsc --noEmit`) succeeds; no console errors or failed requests.
- Internal link crawl covers every route and in-page section anchor; zero broken internal links.
- 390 / 834 / 1440 px viewports: zero horizontal overflow on `/`, `/downloads`, `/privacy`, `/docs`.
- OS detection verified for macOS, Windows, and Android user agents (primary CTA + other-platform links).
- Lighthouse (Chromium, local static server) on all four routes, desktop and mobile:
  **Performance 100, Accessibility 100, Best Practices 100, SEO 100** on every page
  (CLS `0`, TBT `0–40 ms`).

## Project layout

```
website/
  index.html, privacy/, docs/, downloads/   Static HTML entries (base-aware via Vite)
  release-manifest.json                     Bundled latest stable release
  scripts/sync-release-manifest.mjs         Refresh manifest from latest GitHub Release
  public/                                   favicon, app icon, OG image, robots.txt, _headers
  src/
    main.tsx, App.tsx                       Router + route shell
    components/                             Navbar, Footer, Hero, BridgePreview, BentoFeatures,
                                            SecuritySection, DownloadsSection, VerifyGuide, Toc, icons
    pages/                                  HomePage, DownloadsPage, PrivacyPage, DocsPage, NotFoundPage
    content/privacy.ts                      PRIVACY_POLICY.md raw import + TOC/meta extraction
    data/                                   release manifest normalizer + React context
    hooks/                                  useOS (UA detection), useCopy
    styles/                                 base.css, home.css, pages.css (design tokens + responsive layout)
  vite.config.ts                            Multi-page build, base path, placeholders, 404.html fallback
```
