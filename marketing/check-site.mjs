// Test only the checked-in pages. The browser has no live origin or user profile.
import { strict as assert } from 'node:assert';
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
    for (const path of ['', 'support/', 'privacy/', 'guide/']) {
      await page.goto(host + '/' + locale + '/' + path);
      const links = await page.locator('a').evaluateAll(els => els.map(el => el.href));
      for (const href of links) {
        const url = new URL(href);
        if (url.origin !== host) continue;
        const target = file(url.pathname);
        assert(existsSync(target), href);
        if (url.hash) assert(readFileSync(target, 'utf8').includes('id="' + url.hash.slice(1) + '"'), href);
      }
      for (const width of [1366, 375, 1024, 320]) {
        await page.setViewportSize({ width, height: 846 });
        assert(await page.evaluate(() => document.documentElement.scrollWidth) <= width, page.url());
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
  assert.deepEqual(errors, []);
  console.log('Verified 8 localized pages at 4 widths, internal links and all 3 demos.');
} finally {
  await browser.close();
}
