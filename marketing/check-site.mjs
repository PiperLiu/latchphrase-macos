// Test only the checked-in pages. The browser has no live origin or user profile.
import { strict as assert } from 'node:assert';
import { shortcutCount } from './shortcuts.mjs';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT_PATH || 'playwright');
const root = fileURLToPath(new URL('./site/', import.meta.url));
const host = 'https://latchphrase.birdybank.top';
const file = path => join(root, path.endsWith('/') ? path + 'index.html' : path);
const csp = readFileSync(join(root, '_headers'), 'utf8').match(/Content-Security-Policy: (.+)/)[1];
const browser = await chromium.launch({
  channel: 'chrome', headless: true, args: ['--disable-background-networking'],
});
try {
  const page = await browser.newPage({ reducedMotion: 'reduce' });
  page.setDefaultTimeout(5000);
  const errors = [];
  const titles = new Set();
  const shortcutSets = [];
  const counterpart = lang => lang === 'zh' ? 'en' : 'zh';
  const descriptions = new Set();
  const sitemap = readFileSync(join(root, 'sitemap.xml'), 'utf8');
  const store = 'https://apps.apple.com/app/id6847141948';
  page.on('pageerror', err => errors.push(err.message));
  page.on('console', msg => { if (msg.type() === 'error') errors.push(msg.text()); });
  await page.route('**/*', route => {
    const url = new URL(route.request().url());
    const path = file(url.pathname);
    if (url.origin !== host || !existsSync(path)) {
      errors.push('Unexpected URL ' + url.href);
      return route.abort();
    }
    return route.fulfill({ path, headers: { 'Content-Security-Policy': csp } });
  });

  for (const locale of ['zh', 'en']) {
    for (const path of ['', 'support/', 'privacy/', 'guide/', 'security/']) {
      await page.goto(host + '/' + locale + '/' + path);
      const title = await page.title();
      const description = await page.locator('meta[name=description]').getAttribute('content');
      assert(title.includes('Latchphrase') && !titles.has(title));
      assert(description.length > 18 && !descriptions.has(description));
      titles.add(title);
      descriptions.add(description);
      const canonical = await page.locator('link[rel=canonical]').getAttribute('href');
      assert.equal(canonical, page.url());
      assert(sitemap.includes('<loc>' + canonical + '</loc>'));
      for (const [lang, entry] of [['en', 'en'], ['zh-Hans', 'zh'], ['x-default', path ? 'en' : '']]) {
        const target = entry ? host + '/' + entry + '/' + path : host + '/';
        assert.equal(await page.locator('link[hreflang="' + lang + '"]').getAttribute('href'), target);
      }
      const card = await page.locator('meta[property="og:image"]').getAttribute('content');
      assert.equal(card, host + '/assets/' + locale + '-share.png');
      const bytes = readFileSync(file(new URL(card).pathname));
      assert.equal(bytes.readUInt32BE(16), 1200);
      assert.equal(bytes.readUInt32BE(20), 630);
      const data = JSON.parse(await page.locator('script[type="application/ld+json"]').textContent());
      const [site, app, current] = data['@graph'];
      assert.equal(current.url, canonical);
      assert.equal(current.about['@id'], app['@id']);
      assert.equal(current.isPartOf['@id'], site['@id']);
      assert.equal(app.softwareVersion, '1.0.0');
      assert(!app.aggregateRating && !app.review && !app.downloadUrl);
      if (path === 'security/') {
        assert.equal(current.mainEntity.length, 7);
        for (const q of current.mainEntity) {
          const selector = new URL(q['@id']).hash;
          assert.equal(await page.innerText(selector + ' h2'), q.name);
          assert.equal(await page.innerText(selector + ' p'), q.acceptedAnswer.text);
        }
      }
      const alternate = page.locator('header .langs a');
      const counterpartUrl = host + '/' + counterpart(locale) + '/' + path;
      assert.equal(await alternate.evaluate(a => a.href), counterpartUrl);
      assert.equal(await alternate.getAttribute('hreflang'), locale === 'en' ? 'zh-Hans' : 'en');
      if (path === 'guide/') {
        const shortcuts = await page.locator('#keys table kbd').allTextContents();
        assert.equal(shortcuts.length, shortcutCount);
        assert.equal(await page.locator('#keys table caption').count(), 4);
        assert(description.includes(String(shortcutCount)));
        shortcutSets.push(shortcuts);
      }
      if (path) {
        const topics = await page.locator('.doc section[id]').evaluateAll(nodes => nodes.map(n => n.id));
        for (const id of topics) {
          const link = page.locator('#' + id + ' .section-language');
          assert.equal(await link.evaluate(a => a.href), counterpartUrl + '#' + id);
        }
      }
      const links = await page.locator('a').evaluateAll(els => els.map(el => el.href));
      if (!path || path === 'security/' || path === 'support/') assert(links.includes(store));
      for (const href of links) {
        assert(!/\.(?:dmg|pkg|zip|app)(?:[?#]|$)/i.test(href));
        const url = new URL(href);
        if (url.origin !== host) continue;
        const target = file(url.pathname);
        assert(existsSync(target), href);
        if (url.hash) assert(readFileSync(target, 'utf8').includes('id="' + url.hash.slice(1) + '"'), href);
      }
      for (const width of [1366, 768, 375, 1024, 320]) {
        await page.setViewportSize({ width, height: 846 });
        assert(await page.evaluate(() => document.documentElement.scrollWidth) <= width, page.url() + ' at ' + width);
        if (process.env.PREVIEW_DIR && [1366, 375].includes(width) && ['', 'security/'].includes(path)) {
          const name = locale + (path ? '-questions-' : '-home-') + width + '.png';
          await page.screenshot({path: join(process.env.PREVIEW_DIR, name), fullPage: true, animations: 'disabled'});
        }
      }
      if (path === 'guide/') {
        const url = page.url();
        await page.goto(url + '#keys');
        await page.waitForFunction(() => document.querySelector('header .langs a').hash === '#keys');
        await alternate.click();
        assert.equal(page.url(), counterpartUrl + '#keys');
        await page.waitForFunction(() => Math.abs(document.querySelector('#keys').getBoundingClientRect().top) < 32);
        await page.locator('main nav a[href="#agent"]').click();
        await page.waitForFunction(() => document.querySelector('header .langs a').hash === '#agent');
        await page.locator('#agent .section-language').click();
        assert.equal(page.url(), url + '#agent');
        await page.waitForFunction(() => Math.abs(document.querySelector('#agent').getBoundingClientRect().top) < 32);
        await page.waitForFunction(() => document.querySelector('header .langs a').hash === '#agent');
        if (process.env.PREVIEW_DIR) {
          for (const width of [1366, 375, 320]) {
            await page.setViewportSize({width, height: 850});
            for (const id of ['keys','start']) {
              await page.goto(url + '#' + id);
              await page.locator('#'+id).scrollIntoViewIfNeeded();
              await page.screenshot({path: join(process.env.PREVIEW_DIR, locale + '-' + id + '-' + width + '.png')});
            }
          }
        }
      }
      if (path) continue;
      await page.setViewportSize({ width: 1366, height: 850 });
      for (const tab of ['copy', 'agent', 'search', 'export', 'journal']) {
        await page.locator('.block:not(.lab) [data-switch="' + tab + '"]').click();
      }
      for (const demo of ['save', 'copy']) {
        await page.locator('#demo [data-switch="' + demo + '"]').click();
        const sample = await page.innerText('#result');
        await page.click('#step');
        await page.waitForFunction(() => !document.querySelector('#step').disabled);
        assert.notEqual(sample, await page.innerText('#result'));
        await page.click('#step');
        await page.waitForFunction(v => document.querySelector('#result').innerText === v, sample);
      }
      await page.click('#demo [data-switch="agent"]');
      await page.click('#step');
      await page.click('#step');
      await page.click('#revoke');
      assert.match(await page.innerText('#phase'), /REVOKED/);
      await page.click('#reset');
      for (let i = 0; i < 3; i++) await page.click('#step');
      assert.match(await page.innerText('#phase'), /0 \/ 1/);
    }
  }
  assert.deepEqual(shortcutSets[0], shortcutSets[1]);
  assert.equal(titles.size, 10);
  assert.equal((sitemap.match(/<loc>/g) || []).length, 11);
  assert.equal((sitemap.match(/<xhtml:link/g) || []).length, 33);
  assert.deepEqual(errors, []);
  console.log('Verified 10 pages at 5 widths, language switching, shortcuts, metadata, FAQ, store links and 3 demos.');
} finally {
  await browser.close();
}
