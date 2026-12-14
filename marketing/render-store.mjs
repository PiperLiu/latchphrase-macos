// Compose localized store posters with actual retina AppKit captures and a static diagram.
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { readFileSync, mkdirSync } from 'node:fs';
const {chromium}=createRequire(import.meta.url)(process.env.PLAYWRIGHT_PATH || 'playwright');
process.chdir(fileURLToPath(new URL('.',import.meta.url)));
const styles=`
*{box-sizing:border-box}body{margin:0;color:#f7f9ff;font:24px/1.5 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;background:radial-gradient(ellipse at 70% 70%,var(--bg),transparent 62%),#070c18;position:relative;min-height:900px;overflow:hidden}
body:before,body:after{content:"";position:absolute;inset:0;pointer-events:none;z-index:-1}body:before{background:linear-gradient(90deg,#bbccff0b 1px,transparent 1px),linear-gradient(#bbccff0b 1px,transparent 1px);background-size:48px 48px}body:after{border:1px solid #98adff38;border-radius:50%;inset:130px -262px -295px 302px;transform:rotate(-26deg);outline:1px dashed #9baeff33;outline-offset:22px}
header{position:absolute;top:35px;left:69px;right:69px;display:flex;justify-content:space-between;align-items:center}
.brand{font-weight:640;letter-spacing:-1px;display:flex;align-items:center;gap:11px;font-size:25px}.brand img{width:47px}
.id,small{font:16px/1.4 ui-monospace,Menlo,monospace;letter-spacing:.1em;color:#b7c3de}.id b{color:var(--tint);font-weight:600}
h1{line-height:1.03;font-size:76px;letter-spacing:-3.3px;margin:0 0 22px;font-weight:680}h1 span{color:var(--tint)}html[lang=zh] h1{letter-spacing:-1.5px;font-size:71px;line-height:1.18}
.center{text-align:center;padding:101px 55px 0}.center h1{font-size:67px;margin-bottom:12px}.center p{margin-bottom:32px}
p{color:#c4cfe5;line-height:1.52;margin:0;font-size:25px}
figure{margin:auto;position:relative;overflow:hidden;border-radius:18px;border:1px solid #ffffff4a;box-shadow:0 28px 70px #0008,0 1px 6px #0007;width:fit-content;background:#1e1e20}
figure img{display:block;object-fit:contain;border:none;max-width:100%}
.center img{width:993px}.tools{height:31px;display:flex;align-items:center;gap:7px;padding-left:13px;background:linear-gradient(#38383b,#2b2b2d);justify-content:flex-start}
.tools i{background:#ff635a;width:10px;height:10px;border-radius:50%}.tools i+i{background:#ffbc3c}.tools i+i+i{background:#2aca47}.tools label{position:absolute;left:50%;transform:translateX(-50%);font-size:13px;color:#e1e5ef}
.split{display:grid;grid-template-columns:530px 1fr;gap:44px;align-items:center;padding:109px 70px 35px;height:900px}
.split figure img{width:100%;max-height:640px}
.split h1{font-size:65px}.split p{font-size:24px}.split small{color:var(--tint);display:block;margin-bottom:22px}
.chain{margin-top:44px}.point{display:flex;align-items:flex-start;gap:23px;position:relative;min-height:86px}.point:not(:last-child):before{content:"";position:absolute;top:42px;height:44px;left:20px;border-left:1px dashed #adbcdf91}
.number{font:16px/40px Menlo,monospace;text-align:center;color:var(--tint);background:#131e32;border:1px solid #8193bc77;border-radius:50%;width:42px;height:42px;flex:none}
.point strong{display:block;font-weight:590;font-size:23px;color:#fff}.point p{font-size:18px;color:#a8bada}
.split.agent{grid-template-columns:444px 1fr;gap:32px}.split.agent h1{font-size:59px}.agent figure img{width:832px}
.split.copy{grid-template-columns:550px 1fr}.split.copy figure{max-width:615px}
.split.export figure{width:715px}.split.export{grid-template-columns:530px 1fr}
`;
const png=name=>'data:image/png;base64,'+readFileSync('site/assets/'+name+'.png').toString('base64');
const browser=await chromium.launch({channel:'chrome',headless:true,args:['--disable-background-networking']});
try{
 const page=await browser.newPage({offline:true,viewport:{width:1440,height:900},deviceScaleFactor:2});
 for(const lang of ['en','zh']){
  const t=(a,b)=>lang==='zh'?b:a;
  const items=[
   ['editor','WORKSPACE','#364def','#a6b7ff',t('Your files. <span>Encrypted on Mac.</span>','你的文件，<span>在 Mac 上加密保存。</span>'),t('Write notes and edit code in one local workspace. No account required.','写笔记、改代码，都在本机加密项目里完成，无需注册。')],
   ['search','SEARCH','#006b77','#86e3d6',t('Find <span>that one line.</span>','搜遍项目，<span>直达那一行。</span>'),t('Search across files with ⇧⌘F. Jump to a file and line with ⌘P.','按 ⇧⌘F 跨文件搜索，按 ⌘P 输入文件名和行号快速跳转。')],
   ['copy','CLIPBOARD','#873924','#ff9d6a',t('Copy the text.<br><span>Send ciphertext.</span>','复制选区，<br><span>只发密文。</span>'),t('Use a second trusted channel for the key. Anyone with both can read the text.','密钥走另一条可信渠道。拿到两部分的人都能读到原文。'),'⇧⌘C　/　AES-256-GCM',[
      [t('Review the selection','核对选区'),t('Check the exact text before copying.','复制前先检查实际内容。')],
      [t('Paste the encrypted message','先粘贴加密消息'),t('The app generates a fresh random key.','每条消息使用新的随机密钥。')],
      [t('Send the key separately','再单独传递密钥'),t('Keep the two parts apart.','避免把两部分发在同一个对话里。')]]],
   ['agent','LOCAL MCP','#24479c','#8cd3ff',t('One snapshot.<br><span>One read.</span>','一份快照，<br><span>只读一次。</span>'),t('A paired client can save or forward plaintext. Check every page first.','客户端可保存或转发明文。确认前请逐页检查。'),'MCP　/　STDIO',[
      [t('Pair a local client','配对本机客户端'),t('Verify its eight-digit code.','核对客户端返回的八位数字。')],
      [t('Choose the scope','选择范围'),t('An excerpt, file or selection list.','只分享选区、当前文件或多选清单。')],
      [t('Allow one read','授权读取一次'),t('Revoke unused access at any time.','未读取时可随时撤销。')]]],
   ['export','STORAGE','#29397e','#afbcff',t('Save locally.<br><span>Back up safely.</span>','本机保存，<br><span>独立加密备份。</span>'),t('Protect a portable backup with a separate password. Keep that password safe.','导出时设置独立密码，换台 Mac 也能导入。请妥善保管备份密码。'),'VAULT　/　.latchpkg',[
      [t('Unlock in memory','内存中解锁'),t('Argon2id helps protect the project key.','通过 Argon2id 派生密钥以保护项目密钥。')],
      [t('Encrypt on save','保存时加密'),t('AES-GCM seals the files and manifest.','AES-GCM 加密文件内容与私有清单。')],
      [t('Export a separate copy','导出独立副本'),t('Fresh key. No local hint.','新密钥，不带本机密码提示。')]]]
  ];
  const dir='app-store/1.0.0/'+lang;mkdirSync(dir,{recursive:true});
  for(const [i,[key,kicker,bg,tint,headline,desc,shortcut,steps]]of items.entries()){
    const art='<figure>'+(steps?'':'<div class="tools"><i></i><i></i><i></i><label>Latchphrase</label></div>')+'<img src="'+png(lang+'-'+key)+'"></figure>';
    const intro='<h1>'+headline+'</h1><p>'+desc+'</p>';
    const stage=steps?'<main class="split '+key+'"><div><small>'+shortcut+'</small>'+intro+'<div class="chain">'+steps.map(([h,d],n)=>'<div class="point"><div class="number">0'+(n+1)+'</div><div><strong>'+h+'</strong><p>'+d+'</p></div></div>').join('')+'</div></div>'+art+'</main>':'<main class="center">'+intro+art+'</main>';
    await page.setContent('<!doctype html><html lang="'+lang+'"><meta charset="utf-8"><style>'+styles+'</style><body style="--bg:'+bg+';--tint:'+tint+'"><header><div class="brand"><img src="'+png('icon')+'">Latchphrase</div><div class="id"><b>'+kicker+'</b>　/　0'+(i+1)+'　—　05</div></header>'+stage+'</body></html>');
    await page.evaluate(async()=>{await document.fonts.ready;await Promise.all(Array.from(document.images,i=>i.decode()))});
    const overflow=await page.evaluate(()=>[...document.querySelectorAll('h1,p,figure,.point,header')].some(e=>e.getBoundingClientRect().bottom>889||e.getBoundingClientRect().right>1430));
    if(overflow)throw Error(lang+' '+key+' content out of bounds');
    await page.screenshot({path:dir+'/0'+(i+1)+'-'+key+'.png'});
  }
 }
}finally{await browser.close()}
