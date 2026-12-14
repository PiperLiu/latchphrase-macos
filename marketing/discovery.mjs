// The published facts and HTML have the same language, URLs and examples.
const root = 'https://latchphrase.birdybank.top';
const code = 'https://github.com/PiperLiu/latchphrase-macos';
const escape = s => s.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;');
const url = (locale, path) => root + '/' + locale + '/' + path;
const variants = route => [
  ['en', url('en', route)], ['zh-Hans', url('zh', route)],
  ['x-default', route ? url('en', route) : root + '/']
];

export function discovery({ language, route, title, description, navLabel, imageAlt, questions }) {
  const zh = language === 'zh';
  const here = url(language, route);
  const lang = zh ? 'zh-Hans' : 'en';
  const card = url('assets', language + '-share.png');
  const appId = root + '/#app';
  const website = {
    '@type': 'WebSite', '@id': root + '/#website', name: 'Latchphrase',
    url: root + '/', inLanguage: ['en', 'zh-Hans']
  };
  const app = {
    '@type': 'SoftwareApplication', '@id': appId, name: 'Latchphrase', url: url(language, ''),
    operatingSystem: 'macOS 26+', processorRequirements: 'Apple silicon',
    applicationCategory: 'ProductivityApplication', softwareVersion: '1.0.0',
    inLanguage: ['en', 'zh-Hans'], image: root + '/assets/icon.png',
    screenshot: url('assets', language + '-editor.png'),
    author: { '@type': 'Person', name: 'PiperLiu', url: 'https://github.com/PiperLiu' },
    license: code + '/blob/1.0.0/LICENSE', sameAs: [code],
    featureList: zh
      ? ['本机加密笔记与文件', '加密剪贴板', '独立加密备份', 'MCP 单次授权']
      : ['Local encrypted notes and files', 'Encrypted clipboard', 'Encrypted backups', 'One-read MCP access']
  };
  const page = {
    '@type': route === 'security/' ? 'FAQPage' : 'WebPage',
    '@id': here + '#page', name: title, description, url: here,
    inLanguage: lang, isPartOf: { '@id': website['@id'] }, about: { '@id': appId },
    primaryImageOfPage: { '@type': 'ImageObject', url: card, width: 1200, height: 630 }
  };
  if (!route) page.mainEntity = { '@id': appId };
  if (route === 'security/') {
    page.mainEntity = questions.map(({id, title, answer}) => ({
      '@type': 'Question', '@id': here + '#' + id, name: title,
      acceptedAnswer: { '@type': 'Answer', text: answer }
    }));
  }
  if (route) {
    page.breadcrumb = {
      '@type': 'BreadcrumbList',
      itemListElement: [
        { '@type': 'ListItem', position: 1, name: 'Latchphrase', item: url(language, '') },
        { '@type': 'ListItem', position: 2, name: navLabel, item: here }
      ]
    };
  }
  // Do not invent availability, ratings or reviews to obtain a rich result.
  const json = JSON.stringify({ '@context': 'https://schema.org', '@graph': [website, app, page] })
    .replaceAll('<', '\\u003c');
  const meta = (attr, values) => Object.entries(values).map(([key, value]) =>
    '<meta ' + attr + '="' + key + '" content="' + escape(value) + '">').join('');
  return [
    '<title>' + escape(title) + '</title>',
    meta('name', {
      description, robots: 'index,follow,max-image-preview:large,max-snippet:-1',
      'twitter:card': 'summary_large_image', 'twitter:title': title,
      'twitter:description': description, 'twitter:image': card, 'twitter:image:alt': imageAlt
    }),
    meta('property', {
      'og:type': 'website', 'og:site_name': 'Latchphrase', 'og:url': here,
      'og:title': title, 'og:description': description, 'og:image': card,
      'og:image:width': '1200', 'og:image:height': '630', 'og:image:alt': imageAlt,
      'og:locale': zh ? 'zh_CN' : 'en_US', 'og:locale:alternate': zh ? 'en_US' : 'zh_CN'
    }),
    '<link rel="canonical" href="' + here + '">',
    ...variants(route).map(([locale, href]) => '<link rel="alternate" hreflang="' + locale + '" href="' + href + '">'),
    '<script type="application/ld+json">' + json + '</script>'
  ].join('\n');
}

export function sitemap(paths) {
  const urls = [];
  for (const path of paths) {
    const options = variants(path);
    for (const here of new Set(options.map(([, href]) => href))) {
      urls.push('  <url><loc>' + here + '</loc>\n' + options.map(([locale, href]) =>
        '    <xhtml:link rel="alternate" hreflang="' + locale + '" href="' + href + '"/>').join('\n') + '\n  </url>');
    }
  }
  return '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">\n' +
    urls.join('\n') + '\n</urlset>\n';
}
