// Offline publication checks. No GitHub access, Apple credentials or build artifacts needed.
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const origin = 'https://latchphrase.birdybank.top';
const read = name => readFileSync(join(root, name), 'utf8');
const releaseDir = 'marketing/app-store/1.0.0/';
const metadata = JSON.parse(read(releaseDir + 'metadata.json'));
const resources = ['guide/', 'guide/#keys', 'guide/#backup', 'guide/#copy', 'guide/#agent',
  'security/', 'privacy/', 'support/', ''];
const docs = ['README.md', releaseDir + 'release.md'];
const routes = ['', 'guide/', 'security/', 'privacy/', 'support/'];

function assertDestination(link) {
  const url = new URL(link);
  assert.equal(url.origin, origin);
  const path = 'marketing/site' + url.pathname + (url.pathname.endsWith('/') ? 'index.html' : '');
  assert(existsSync(join(root, path)), link);
  if (url.hash) assert(read(path).includes('id="' + url.hash.slice(1) + '"'), link);
}

for (const name of docs) {
  const markdown = read(name);
  const pair = /(?<!!)\[([^\]]+)\]\((https:\/\/latchphrase\.birdybank\.top\/[^)]*)\)/g;
  const rows = markdown.split('\n').filter(s => s.startsWith('|') && s.includes(origin));
  assert.equal(rows.length, resources.length, name);
  for (const suffix of resources) {
    const row = rows.find(r => r.includes('(' + origin + '/en/' + suffix + ')'));
    assert(row, name + ' missing ' + suffix);
    const links = Array.from(row.matchAll(pair));
    assert.deepEqual(links.map(m => m[2]), ['en', 'zh'].map(l => origin + '/' + l + '/' + suffix));
    if (suffix === 'guide/') {
      assert.match(links[0][1], /English tutorial/i);
      assert.match(links[1][1], /中文教程/);
    }
    links.forEach(m => assertDestination(m[2]));
  }
  assert(markdown.includes('https://apps.apple.com/app/id' + metadata.appId));
  assert(!/\]\([^)]*\.(dmg|pkg|app|zip)(?:[?#][^)]*)?\)/i.test(markdown));
}

for (const [locale, prefix] of [['en-US', 'en'], ['zh-Hans', 'zh']]) {
  const base = origin + '/' + prefix + '/';
  const localization = metadata.localizations[locale];
  for (const [key, suffix] of [['marketingURL',''], ['supportURL','support/'], ['privacyURL','privacy/']]) {
    assert.equal(localization[key], base + suffix);
    assertDestination(localization[key]);
  }
  assert.equal(readdirSync(join(root, releaseDir, prefix)).filter(f => f.endsWith('.png')).length, 5);
}

const sections = (lang, route) => {
  const html = read('marketing/site/' + lang + '/' + route + 'index.html');
  const ids = [...html.matchAll(/<section\b[^>]*\bid="([^"]+)"/g)].map(m => m[1]);
  assert.equal(new Set(ids).size, ids.length, lang + '/' + route);
  return ids;
};
for (const path of routes) assert.deepEqual(sections('en', path), sections('zh', path));
for (const [, href] of read('marketing/site/llms.txt').matchAll(/\]\((https:\/\/latchphrase\.birdybank\.top\/[^)]*)\)/g)) {
  assertDestination(href);
}

let relativeLinks = 0;
for (const folder of ['', 'spec', '.github', 'marketing', releaseDir, 'Config/IconSources']) {
  for (const entry of readdirSync(join(root, folder)).filter(f => f.endsWith('.md'))) {
    const name = join(folder, entry);
    const markdown = read(name).replace(/```[^]*?```/g, '');
    for (const [, link] of markdown.matchAll(/\]\(([^)\s]+)\)/g)) {
      if (link.startsWith(origin + '/')) assertDestination(link);
      if (/^[a-z]+:/.test(link)) continue;
      const [path, fragment] = link.split('#');
      const target = path ? resolve(root, dirname(name), path) : resolve(root, name);
      assert(existsSync(target), name + ' → ' + link);
      if (fragment && target.endsWith('.md')) {
        const headings = [...readFileSync(target, 'utf8').matchAll(/^#+ (.+)$/gm)];
        assert(headings.some(m => m[1].toLowerCase().replace(/[^\p{L}\p{N} -]/gu, '').replaceAll(' ', '-') === fragment),
          name + ' → ' + link);
      }
      relativeLinks++;
    }
  }
}
console.log('Verified 9 pairs of links in each publication, 10 localized pages, store URLs and', relativeLinks, 'relative Markdown links.');
