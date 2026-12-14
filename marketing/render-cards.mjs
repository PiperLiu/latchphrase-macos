// Social previews composed from the same local example as the landing page.
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT_PATH || 'playwright');
process.chdir(fileURLToPath(new URL('.', import.meta.url)));
const picture = id => 'data:image/png;base64,' + readFileSync('site/assets/' + id + '.png').toString('base64');
const browser = await chromium.launch({channel: 'chrome', headless: true, args: ['--disable-background-networking']});
try {
  const page = await browser.newPage({viewport: {width: 1200, height: 630}});
  for (const lang of ['en', 'zh']) {
    const t = (en, zh) => lang === 'zh' ? zh : en;
    await page.setContent(`<!doctype html><html lang="${lang}"><meta charset="utf-8"><style>
    * {box-sizing:border-box}
    body {width:1200px;height:630px;margin:0;color:white;background:radial-gradient(ellipse 750px 600px at 86% 58%,#2845cc,transparent),linear-gradient(120deg,#070c18,#121c49);font:24px/1.4 system-ui;overflow:hidden}
    body:before {content:'';position:absolute;inset:0;background:linear-gradient(#b2c9ff0c 1px,transparent 1px),linear-gradient(90deg,#b2c9ff0c 1px,transparent 1px);background-size:44px 44px}
    body:after {content:'';position:absolute;width:790px;height:790px;left:520px;top:-85px;border:1px solid #96acff65;border-radius:50%;outline:1px dashed #8599e58c;outline-offset:25px}
    header {position:absolute;left:62px;top:58px;display:flex;gap:16px;align-items:center;font-weight:680;font-size:36px;letter-spacing:-1.6px}
    header img {width:78px}
    h1 {position:absolute;left:68px;top:216px;margin:0;letter-spacing:-.055em;font-size:64px;line-height:1.1}
    :lang(zh) h1 {font-size:58px;line-height:1.25;letter-spacing:-.03em}
    em {font-style:normal;color:#b8c5ff}
    p {position:absolute;left:70px;top:379px;font-size:24px;color:#cbd3ef;margin:0;width:435px}
    small {position:absolute;left:71px;top:532px;color:#abbcff;font:20px monospace;letter-spacing:2px}
    small:before {display:inline-block;content:'';width:10px;height:10px;border-radius:50%;margin-right:15px;background:#ff895a}
    figure {margin:0;position:absolute;left:542px;top:92px;width:726px;padding-top:29px;box-shadow:0 19px 60px #0008;border:1px solid #ffffff55;background:linear-gradient(#363638,#1f1f20);border-radius:17px;overflow:hidden;z-index:1}
    figure:before {position:absolute;content:'';border-radius:50%;top:10px;left:13px;width:10px;height:10px;background:#f76b60;box-shadow:16px 0 #e7b248,32px 0 #64c659}
    figure img {width:100%;display:block}
    </style><body><header><img src="${picture('icon')}">Latchphrase</header>
    <h1>${t('Private notes.<br><em>Local keys.</em>','私密笔记，<br><em>密钥留在本机。</em>')}</h1>
    <p>${t('Encrypted files and notes for Mac.','Mac 上的加密笔记与文件保险箱。')}</p>
    <small>${t('OPEN SOURCE　/　macOS','开放源码　/　macOS')}</small>
    <figure><img src="${picture(lang + '-editor')}"></figure></body></html>`);
    await page.evaluate(async () => {await document.fonts.ready; await Promise.all([...document.images].map(i => i.decode()))});
    if (!await page.evaluate(() => document.body.offsetHeight === 630 &&
        document.querySelector('h1').getBoundingClientRect().right < 541 &&
        document.querySelector('h1').getBoundingClientRect().bottom < 379)) {
      throw Error('Check headline bounds for ' + lang);
    }
    await page.screenshot({path: 'site/assets/' + lang + '-share.png'});
  }
} finally {
  await browser.close();
}
