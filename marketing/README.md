# Latchphrase on the web and the Mac App Store

The deployable site is [site/](site/). Only that directory is public on Cloudflare Pages. All images use invented Night Atlas notes in the app's native macOS views. When replacing a capture, review the entire visible window for real project names, user details, credentials, paths and pairing data.

[English tutorial](https://latchphrase.birdybank.top/en/guide/) · [中文教程](https://latchphrase.birdybank.top/zh/guide/)

## Website

Run these commands in this directory with Node.js 22 or later.

```sh
node build.mjs
python3 -m http.server 8080 --bind 127.0.0.1 --directory site
```

Visit `http://127.0.0.1:8080/en/` and `/zh/`. Each language has a product overview, tutorial and keyboard reference, security FAQ, privacy policy and support page. The root picks a language locally. The website uses no CDN libraries, telemetry or persistent browser storage. The browser demos encrypt fixed samples in memory with Web Crypto. They illustrate individual steps, not the app's complete package format. Pairing and one-read access are simulated. The site never accesses the clipboard, a vault or an MCP client.

For a repeatable offline smoke test, run `node check-site.mjs` with Playwright and Google Chrome installed. The browser tools are optional and are not part of the app or site. Set `PLAYWRIGHT_PATH` to the absolute path of an existing Playwright module when it is not on Node's module path.

### Discovery and distribution

The Mac App Store is the recommended installation channel. Link to the official listing with accurate review status. Public GitHub assets are source, documentation and screenshots only. Keep background builds and deployment manual.

Edit `questions.mjs` to update the seven release-specific answers and source links. Each answer appears in both the visible security FAQ and its structured data. `discovery.mjs` maintains page metadata, language alternates and the sitemap. `llms.txt` is a plain-text index of public documentation. Nothing on the site grants access to private app data. When the official app becomes available, revisit the review status in the generator, FAQ, GitHub release and project README. Never invent a review, rating or store availability.

Run `node render-cards.mjs` to recreate the two 1200 × 630 link previews. Run `node check-site.mjs` after rebuilding. The offline check covers 10 localized pages at five widths, metadata, visible answers, screenshots, store links and interactions. Cloudflare can append its own managed robots directives. Inspect the deployed response and sitemap, including localized URLs and support links.

### Deployment

Commit the generated HTML alongside the generator, scripts, styles and new captures. Upload the **contents** of `site/` to the `latchphrase-site` Pages project. A direct-upload ZIP should contain `index.html` and `_headers` at its root. Never upload signing material, app archives or the repository root. Verify both languages at [latchphrase.birdybank.top](https://latchphrase.birdybank.top/) after deployment.

## GitHub releases

[1.0.0/release.md](app-store/1.0.0/release.md) is the published bilingual release text. Keep the English and Simplified Chinese resource table in the root README and the release notes in sync. The guide and the keyboard shortcuts have separate direct links. The public release links to the Mac App Store and distributes source only.

Run `node check-links.mjs` after `node build.mjs`. This local check compares both language columns, anchor destinations, site routes, localized App Store URLs and relative Markdown links. It does not publish or dispatch a workflow.

## Store listing

[1.0.0/metadata.json](app-store/1.0.0/metadata.json) contains the public listing copy and a reproducible review walkthrough. Private review contacts belong in App Store Connect only. Keep the download status accurate until Apple makes a version available.

Run `node render-store.mjs` on macOS with Playwright and Google Chrome to compose the ten 2880 × 1800 PNGs. Review them at full size. Upload `en/` for English (US) and `zh/` for Simplified Chinese, in numeric order within each locale. They are independent sets. The archive and signing steps are in the [development guide](../spec/development.md).
