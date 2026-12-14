import { shortcutCount, shortcutTables } from './shortcuts.mjs';
import { discovery, sitemap } from './discovery.mjs';
import { questions } from './questions.mjs';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
process.chdir(path.dirname(fileURLToPath(import.meta.url)));
const github='https://github.com/PiperLiu/latchphrase-macos';
const mail='piperliu@foxmail.com';
const origin='https://latchphrase.birdybank.top';
const store='https://apps.apple.com/app/id6847141948';
const pages=['','guide/','support/','privacy/','security/'];
const asset=(s)=>'/assets/'+s;
const save=(p,s)=>{fs.mkdirSync(path.dirname('site/'+p),{recursive:true});fs.writeFileSync('site/'+p,s)};
const esc=s=>s.replaceAll('&','&amp;').replaceAll('"','&quot;').replaceAll('<','&lt;');
const icon='<img src="/assets/icon.png" alt="" width="41" height="41">';
const langIcon='<svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="10"/><ellipse cx="12" cy="12" rx="4.3" ry="10"/><path d="M2 12h20"/></svg>';
let stars='';
for(let i=0;i<148;i++){stars+=`<circle cx="${(i*193+37)%928}" cy="${(i*i*159+49*i+71)%720}" r="${i%7===0?1.6:.8}" fill="white" opacity="${(i%6+1)/8}"/>`}
const orbit=`<svg class="sky" aria-hidden="true" viewBox="0 0 940 720" preserveAspectRatio="xMidYMid slice">${stars}<g stroke="#8092ff" stroke-width="1" opacity=".42" fill="none"><ellipse cx="530" cy="326" rx="436" ry="278" transform="rotate(-22 530 326)"/><circle cx="656" cy="422" r="342" stroke-dasharray="3 8"/><circle cx="656" cy="422" r="348"/></g><path d="m655 8 0 23m-11-11h22" stroke="#ff9468" stroke-width="2"/></svg>`;
for(const l of ['en','zh']){
  const zh=l==='zh', other=zh?'en':'zh', loc=zh?'zh-Hans':'en', t=(a,b)=>zh?b:a;
  const base='/'+l+'/';
  const file=(id)=>asset(l+'-'+id+'.png');
  // Reserve each language's actual image area before lazy loading so section links stay aligned.
  const fig=(id,title)=>{
    const source=file(id);
    const png=fs.readFileSync('site'+source);
    const dimensions=' width="'+png.readUInt32BE(16)+'" height="'+png.readUInt32BE(20)+'"';
    return '<img loading="lazy" alt="'+esc(title)+'" src="'+source+'"'+dimensions+'>';
  };
  const a=(href,title,cs='')=>'<a class="'+cs+'" href="'+href+'">'+title+'</a>';
  const links=[t('Overview','概览'),t('Guide','教程'),t('Support','支持'),t('Privacy','隐私'),t('Security','安全问答')];
  const faq=questions(t);
  const titles=[
    t('Latchphrase — Encrypted notes, files and clipboard for Mac','Latchphrase — Mac 加密笔记、文件保险箱与剪贴板加密'),
    t('Latchphrase for Mac — Setup, keyboard shortcuts and MCP guide','Latchphrase 使用教程 — 快捷键、加密备份与 MCP 配对'),
    t('Latchphrase support — Passwords, imports and MCP troubleshooting','Latchphrase 技术支持 — 忘记密码、导入失败与 Agent 排查'),
    t('Latchphrase privacy policy — Mac app and website','Latchphrase 隐私政策 — Mac 应用和网站如何处理数据'),
    t('Latchphrase security FAQ — Local encryption, clipboard and MCP','Latchphrase 安全问答 — 本地文件加密、剪贴板与 AI 访问')
  ];
  const summaries=[
    t('Keep notes, code and files in encrypted projects on your Mac. Search offline, back up with a separate password and approve one MCP read at a time. Open source.','用开源 Mac 应用 Latchphrase 在本机加密保存笔记、代码和文件。支持离线搜索、独立密码备份、剪贴板密文与密钥分开发送，以及逐次授权的 MCP 读取。'),
    t('Create an encrypted project, browse '+shortcutCount+' shortcut entries, restore a .latchpkg backup, send an encrypted message and pair a local MCP client.','从第一个加密项目开始，查阅 '+shortcutCount+' 组 Mac 快捷键，学习恢复 .latchpkg 加密备份、分开发送密文和密钥、给本机 MCP 客户端授予一次读取权限。'),
    t('Find help for forgotten passwords, file imports, encrypted saves and local MCP clients. Learn how to contact the developer without sending private data.','排查 Mac 本机密码解锁、文件导入、加密保存和 MCP 配对问题。了解如何在不发送私人文件或密钥的情况下联系开发者。'),
    t('What the Latchphrase Mac App Store edition stores locally, when text leaves the app, and how to delete projects or contact the developer.','了解 Latchphrase 商店版在 Mac 本机保存哪些信息、文本何时离开应用，以及如何删除项目或联系开发者。'),
    t('Seven answers with source references on Argon2id and AES-GCM, imported originals, clipboard history, AI agent access and recovering an encrypted backup.','从 1.0.0 源码核对 Argon2id 和 AES-GCM 的作用、导入后原件是否加密、剪贴板历史的风险、MCP 授权范围和备份迁移步骤。')
  ];
  const tag=(text)=>'<div class="kicker">'+text+'</div>';
  const page=(i,body)=>{
    const here=base+pages[i],alt='/'+other+'/'+pages[i];
    const nav=[0,1,4,2,3].map(j=>'<a '+(i===j?'aria-current="page" ':'')+'href="'+base+pages[j]+'">'+links[j]+'</a>').join('');
    const Brand=a(base,icon+'Latchphrase','brand');
    const metadata=discovery({
      language:l, route:pages[i], title:titles[i], description:summaries[i], navLabel:links[i],
      imageAlt:t('Latchphrase for Mac with the Night Atlas sample project','Latchphrase 与「观星手记」示例项目'),
      questions:faq
    });
    const head='<!doctype html><html lang="'+loc+'"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'+metadata+'<meta name="theme-color" content="#090c13"><link rel="icon" href="/assets/icon.png"><link rel="stylesheet" href="/assets/main.css"><script defer src="/assets/language.js"></script>'+(i===0?'<script defer src="/assets/demo.js"></script>':'')+'</head>';
    const altLang=t('zh-Hans','en');
    const languageLink='<a href="'+alt+'" hreflang="'+altLang+'" lang="'+altLang+'">'+langIcon+t('简体中文','English')+'</a>';
    const header='<header><nav class="wrap">'+Brand+'<div class="links">'+nav+'</div><div class="langs">'+languageLink+'</div></nav></header>';
    const footer='<footer><div class="wrap"><span>© 2026 PiperLiu　·　Latchphrase</span><div class="links">'+a(base+'guide/',t('English tutorial','中文教程'))+a(base+'guide/#keys',t('Shortcuts','快捷键'))+a(base+'security/',links[4])+a(base+'support/',links[2])+a(base+'privacy/',links[3])+a(github,'GitHub ↗')+'</div></div></footer>';
    save(here.slice(1)+'index.html',head+'<body>'+header+'<main>'+body+'</main>'+footer+'</body></html>');
  };
  const shots=[
    ['journal',t('Notes','笔记'),t('Write inside the vault.','在加密项目里写作'),t('Keep Markdown notes and reference files in one tree. Switch tabs or pause typing to save your latest edit in encrypted form.','把 Markdown 笔记和参考文件放进同一棵文件树。短暂停止输入或切换标签时，修改会加密保存。'),'start'],
    ['search',t('Search','搜索'),t('Find that one line.','找到那一句话'),t('Search the unlocked project, including the current draft. Enter a filename and line number in Quick Open to go straight there.','跨文件搜索会包含当前草稿。在快速打开中输入文件名和行号，就能直达目标。'),'navigate'],
    ['export',t('Backup','备份'),t('Give the backup its own key.','备份使用独立密钥'),t('Export a project or file to a .latchpkg package with a separate password. Import it as a new project on another Mac.','将项目或单个文件用独立密码导出为 .latchpkg 加密包。在另一台 Mac 上导入，创建新项目。'),'backup'],
    ['copy',t('Clipboard','剪贴板'),t('Send the two parts separately.','密文与密钥分开发送'),t('Review the selection. Copy the encrypted message, paste it, then send the key over a different trusted channel.','先核对选区，复制密文并粘贴，之后再用另一条可信渠道传递密钥。'),'copy'],
    ['agent',t('Agent access','Agent 访问'),t('Approve one snapshot.','只授权一份快照'),t('Pair a local MCP client, review the exact text and allow one read. The rest of your project stays out of reach of the tools.','在本机配对 MCP 客户端，逐页核对将要发出的文本，允许读取一次。工具不能浏览项目中的其他内容。'),'agent']
  ];
  const tabs=items=>'<div class="tabs">'+items.map(([id,label],n)=>'<button aria-pressed="'+(n===0)+'" data-switch="'+id+'">'+label+'</button>').join('')+'</div>';
  const tour=tabs(shots)+shots.map(([id,label,title,copy,link],n)=>'<div class="tour" data-page="'+id+'" '+(n?'hidden':'')+'><div class="art">'+fig(id,label+' · '+title)+'</div><div><div class="serial">0'+(n+1)+' / 05</div><h3>'+title+'</h3><p>'+copy+'</p>'+a(base+'guide/#'+link,t('See the steps →','查看操作步骤 →'))+'</div></div>').join('');
  const demo=[
    ['save',t('Save a file','文件保存'),[
     [t('Unlock in memory','解锁到内存'),t('Argon2id derives a key from your password to unlock the project key.','用 Argon2id 从密码派生密钥，解开项目密钥。')],
     [t('Seal every revision','每次保存重新加密'),t('AES-GCM protects file bytes and the private manifest with fresh nonces.','使用新的随机 nonce，通过 AES-GCM 保护文件内容与私有清单。')],
     [t('Replace the encrypted file','替换原有密文'),t('The app writes ciphertext and atomically replaces the vault. An optional visible name or hint remains readable.','应用先写密文，再原子替换项目文件。选择公开的项目名或提示仍然可见。')]]],
    ['copy',t('Seal a message','加密复制'),[
     [t('Review your exact selection','核对选区'),t('Ordinary clipboard text is readable by other apps. Choose Encrypt & Copy for a separate message and key.','其他应用可能读到普通剪贴板文字。选择「加密并复制」，将密文与密钥分开。')],
     [t('Paste ciphertext first','先粘贴密文'),t('Each message gets a new random key. Copying the key replaces the previous clipboard item.','每条消息都有新的随机密钥。复制密钥会替换之前的剪贴板条目。')],
     [t('Take a second route','密钥另走一条渠道'),t('Use another trusted channel for the key. Anyone who gets both parts can read the message.','使用另一条可信渠道传递密钥。拿到两部分的人都能阅读原文。')]]],
    ['agent',t('Share with an Agent','Agent 访问'),[
     [t('Pair locally','本机配对'),t('The MCP client shows eight digits. Verify them in the app. No files are shared yet.','MCP 客户端显示八位数字。回到应用核对，此时还没有分享任何文件。')],
     [t('Review the snapshot','检查快照'),t('Check all pages. Replacing identifiers may leave secrets in strings and comments.','核对所有页面。即使替换了标识符，注释和字符串也可能含有秘密。')],
     [t('Allow one read','允许一次读取'),t('The client receives plaintext and could forward it. You can revoke unused access, but cannot recall what has been read.','客户端会收到明文，也可能转发内容。你可以撤销未使用的授权，已读取的内容无法收回。')]]]
  ];
  const demos=tabs(demo)+'<div class="instrument"><div>'+demo.map(([id,label,steps],n)=>'<ol class="steps" data-page="'+id+'" '+(n?'hidden':'')+'>'+steps.map(([title,desc])=>'<li><strong>'+title+'</strong>'+desc+'</li>').join('')+'</ol>').join('')+'</div><div class="terminal"><div class="row"><span class="trace" id="phase"></span><button id="reset" class="restart">'+t('Reset ↺','重置 ↺')+'</button></div><pre class="output" id="result" aria-live="polite"></pre><button class="button" id="step">'+t('Start','开始')+'</button><button class="quiet" id="revoke" hidden>'+t('Revoke','撤销授权')+'</button></div></div>';
  const facts=[
    [t('Device only','只在本机'),t('No account, cloud sync or in-app analytics.','无需账号，没有云同步或应用内统计。')],
    [t('Five-minute lock','五分钟闲置锁定'),t('Switching apps hides your workspace immediately.','切换应用时立即隐藏工作区。')],
    [t('Open source','源码开放'),t('Review the Swift implementation on GitHub.','在 GitHub 上核对 Swift 实现。')]];
  const hero='<section class="hero">'+orbit+'<div class="wrap"><div>'+tag('macOS 26+　/　v1.0.0')+'<h1>'+t('Private notes.<br><em>Local keys.</em>','私密笔记，<br><em>密钥留在本机。</em>')+'</h1><p class="intro">'+t('An encrypted workspace for notes, code and files on Mac. Search across your project. Share only the lines you choose.','在 Mac 上加密保存笔记、代码和文件。搜索整个项目，只分享你选中的几行。')+'</p><div class="actions">'+a('#get','Mac App Store ↓','button main')+a('#demo',t('Try a sample ↓','体验交互演示 ↓'),'button')+'</div><p class="require">'+t('Apple silicon · Free at launch · Submitted for review','Apple 芯片 · 首发免费 · 已提交审核')+'</p></div><figure class="stage"><div class="frame"><div class="bar"><i></i><i></i><i></i><span>Latchphrase</span></div><img fetchpriority="high" src="'+file('editor')+'" width="2048" height="1208" alt="'+t('Swift source open in the encrypted Night Atlas project','观星手记项目中的 Swift 文件与目录树')+'"></div><figcaption class="serial">'+t('01 / LOCAL WORKSPACE　·　SAMPLE PROJECT','01 / 本机工作区　·　示例项目')+'</figcaption></figure></div></section>';
  const explore='<section class="wrap sources">'+tag('03　/　SECURITY')+'<h2>'+t('What stays private?','哪些内容仍然私密？')+'</h2>'+
    '<div class="reading">'+[2,3,4].map(i=>a(base+'security/#'+faq[i].id,'<span>'+faq[i].title+'</span><span aria-hidden="true">↗</span>')).join('')+'</div>'+
    a(base+'security/',t('All seven answers and source references →','阅读全部七个问答和源码依据 →'))+'</section>';
  const home=hero+'<section class="band"><div class="wrap">'+facts.map(([k,v])=>'<p><strong>'+k+'</strong>'+v+'</p>').join('')+'</div></section><section class="wrap block" data-tabs>'+tag('01　/　WORKSPACE')+'<h2>'+t('From draft to handoff.','从草稿到分享')+'</h2>'+tour+'</section><section class="lab block" id="demo" data-tabs><div class="wrap">'+tag('02　/　LAB')+'<h2>'+t('Follow the data.','看看数据去了哪里')+'</h2><p class="lead">'+t('Try AES-GCM on a sample sentence in this browser. This illustrates one encryption step, not the vault format. The Agent is simulated. No access to your files, clipboard or real clients.','浏览器会对示例文字执行 AES-GCM 加解密，仅演示其中一步，不生成实际项目文件。Agent 为模拟客户端。演示不读取你的文件、剪贴板，也不连接真实客户端。')+'</p>'+demos+'</div></section>'+explore+'<section id="get" class="wrap end"><div><h2>'+t('Get Latchphrase for Mac','获取 Mac 版 Latchphrase')+'</h2><p>'+t('For the official app, use the Mac App Store. Version 1.0.0 was submitted for review on December 14, 2026. The listing may be unavailable until Apple approves it or in unsupported regions.','请通过 Mac App Store 下载官方版本。1.0.0 已于 2026 年 12 月 14 日提交审核，审核通过前或在尚未上架的地区，商店页面可能无法打开。')+'</p><p>'+t('For developers, GitHub provides ','开发者可以从 GitHub 获取')+a(github,t('source code','源码'))+t(' to build locally. We do not offer unofficial installers.','并自行编译。我们不提供未认证的安装包。')+'</p></div>'+a(store,t('View in Mac App Store ↗','前往 Mac App Store ↗'),'button main')+'</section>';
  page(0,home);
  const paragraph=(s)=>'<p>'+s+'</p>';
  const section=(id,h,body,pageIndex)=>{
    const href='/'+other+'/'+pages[pageIndex]+'#'+id;
    const targetLanguage=t('zh-Hans','en');
    const label=t('中文 · Read “'+h+'” in Simplified Chinese','English · 用英文阅读「'+h+'」');
    const alternate='<a class="section-language" aria-label="'+esc(label)+'" href="'+href+'" hreflang="'+targetLanguage+'"><span lang="'+targetLanguage+'">'+t('中文','English')+'</span></a>';
    return '<section id="'+id+'"><div class="section-heading"><h2>'+h+'</h2>'+alternate+'</div>'+body+'</section>';
  };
  const list=(items)=>'<ol>'+items.map(s=>'<li>'+s+'</li>').join('')+'</ol>';
  const doc=(id,eyebrow,title,desc,sections)=>page(id,'<article class="wrap doc">'+a(base,'Latchphrase / '+links[id],'crumb')+tag(eyebrow)+'<h1>'+title+'</h1><p class="lede">'+desc+'</p><nav>'+sections.map(([anchor,h],n)=>a('#'+anchor,id===4?faq[n].label:h)).join('')+'</nav>'+sections.map(s=>section(...s,id)).join('')+'</article>');
  doc(1,'GUIDE　/　01',t('Latchphrase for Mac','Latchphrase 使用教程'),
    t('Start with a sample note. Learn to lock and reopen it, find a line, make a backup and decide what to share.','先用一篇示例笔记练习锁定和重新打开，再试试定位某一行、备份项目和分享选区。'),[
    ['start',t('Create and edit','新建与编辑'),list([
      t('Choose New Project (⌘N) or import a folder from the library (⌘O). Import keeps the originals. Check the file list and exclusions before proceeding.','在资料库按 ⌘N 创建项目，或按 ⌘O 导入文件夹。检查文件清单和排除规则。导入不会移除原文件。'),
      t('Use a unique password of at least 12 characters and keep it somewhere safe. Turn off name visibility if the name is private. A password hint is readable without the password.','设置至少 12 个字符的独立密码并妥善保管。项目名敏感时请关闭锁定时显示名称。密码提示无需解锁即可读取。'),
      t('Create a text file. Type a few lines and press ⌘S. Wait for Saved & encrypted before locking with ⇧⌘L. Reopen it and verify the text.','新建文本，写几行后按 ⌘S。等状态栏显示「已加密保存」再按 ⇧⌘L 锁定。重新打开并检查内容。'),
      t('To change the interface language, open Latchphrase → Settings → Language. Choose English, 简体中文 or System default.','切换界面语言时，打开「Latchphrase → 设置 → 语言」，选择简体中文、English 或跟随系统。')
    ])+fig('journal',t('Markdown editor','Markdown 编辑器'))],
    ['navigate',t('Files, search and line numbers','文件树、搜索与跳转'),list([
      t('Press ⇧⌘E to focus Files. Click a folder to fold or expand it. Hold Option while clicking to include subfolders. Right-click blank space to create an item at the root or collapse the tree.','按 ⇧⌘E 聚焦文件树。点按文件夹可折叠或展开，按住 Option 再点会包含子文件夹。右键点击树中的空白处，可在根目录新建文件或全部折叠。'),
      t('In an open project, press ⌘P or ⌘O. Enter <code>:8</code> to go to line 8 or <code>December.md:8:3</code> for line 8, column 3 in that file. Numbering starts at 1. Click a folder in the breadcrumb bar to browse its contents.','在已解锁项目中按 ⌘P 或 ⌘O。输入 <code>：8</code> 跳到当前文档的第 8 行，输入 <code>December.md:8:3</code> 跳到该文件第 8 行第 3 列。行列均从 1 开始。点按面包屑中的文件夹可以浏览目录。'),
      t('Use ⌘F for the current text and ⇧⌘F for the project. Right-click a folder to search only there. Project search shows up to 500 matches, including your current draft.','按 ⌘F 查找当前文本，按 ⇧⌘F 搜索整个项目，右键点击文件夹可限定搜索范围。项目搜索包含当前草稿，最多显示 500 处匹配。'),
      t('UTF-8 files over 2 MB open in read-only pages. ⌘F searches one page. Project search and ⌃G reach other pages.','超过 2 MB 的 UTF-8 文本以只读方式分页打开。⌘F 只查找当前页，项目搜索和 ⌃G 可跨页定位。')
    ])+fig('search',t('Search matches grouped by file','按文件分组的搜索结果'))],
    ['unlock',t('Password and device unlock','密码与本机解锁'),list([
      t('Unlock a project with its password. In Settings, choose Enable device unlock on this Mac if available. Follow the macOS authentication prompt. Repeat for each project you want to enable.','先用密码解锁项目。在「设置」中选择「在这台 Mac 上启用本机解锁」（如可用），按 macOS 提示验证身份。每个项目需分别启用。'),
      t('Lock with ⇧⌘L and try Unlock with Touch ID or Mac login. Keep the project password. The device credential works on this Mac only and can be removed in Settings.','按 ⇧⌘L 锁定，再试用「使用触控 ID 或 Mac 登录密码解锁」。请保留项目密码。本机凭据仅限这台 Mac，可在设置中移除。'),
      t('Switching apps hides the workspace immediately. Locking ends the session and revokes unused Agent access. The app locks after five idle minutes.','切换应用会立即隐藏工作区。锁定会结束会话并撤销未使用的 Agent 授权。闲置五分钟后应用会自动锁定。')
    ])+paragraph(a(base+'support/#password',t('If you forgot a password →','忘记密码时怎么办 →')))],
    ['backup',t('Backup and restore','备份与恢复'),list([
      t('Press ⌥⌘E. Select the project or one file. Use a separate password. Exported packages omit the public name and password hint.','按 ⌥⌘E，选择整个项目或单个文件。使用独立的导出密码。加密包不带公开名称和密码提示。'),
      t('Save the .latchpkg on a trusted volume. Keep the password elsewhere. To verify, import the package in the library and set a new local password.','把 .latchpkg 存到可信介质，密码分开保管。回到资料库导入该包，设置新的本机密码以验证备份。'),
      t('Device unlock is specific to one Mac. It cannot restore a package. Version 1.0.0 reads format 3 only.','本机解锁只对当前 Mac 生效，不能恢复加密包。1.0.0 只支持格式 3。')
    ])+fig('export',t('Encrypted export','导出加密项目'))],
    ['copy',t('Encrypt and decrypt clipboard text','剪贴板加密与解密'),list([
      t('Select text and press ⇧⌘C to encrypt the exact selection. To use text already on the clipboard, choose Clipboard → Encrypt clipboard text. Review the preview, choose Latchphrase and leave the key separate.','选中文字后按 ⇧⌘C 只加密选中的内容。若文字已在剪贴板中，请选择「剪贴板 → 加密剪贴板文字」。核对预览，选择 Latchphrase 格式，保持密钥分开发送。'),
      t('Copy the encrypted message and paste it into the destination first. Return to Message & Key, copy the key and send it through a different trusted channel. The key replaces the previous clipboard item.','先复制加密消息并粘贴到目标对话。回到「消息与密钥」，再复制密钥，通过另一条可信渠道发送。复制密钥会替换剪贴板里的消息。'),
      t('The recipient opens Clipboard → Decrypt message in an unlocked project, pastes the Latchphrase message and enters the separate key. Never run scripts from untrusted messages.','接收方在已解锁的项目中选择「剪贴板 → 解密消息」，粘贴 Latchphrase 格式的密文，再输入单独收到的密钥。不要运行来历不明的脚本。'),
      t('Latchphrase clears its unchanged copy after 60 seconds or on lock. A clipboard manager may retain it. Sending the key with the message, or exposing both to the same reader, lets that reader decrypt the text.','如果剪贴板内容未被替换，Latchphrase 会在 60 秒后或锁定时清除本次复制。剪贴板历史工具仍可能保存副本。把密钥和密文放在一起，或让同一方获取两者，对方就能还原原文。')
    ])+fig('copy',t('Separate-key clipboard mode','密钥分开传递'))],
    ['selections',t('Collect lines from several files','跨文件收集片段'),list([
      t('Select text and press ⇧⌘P to add the entire lines to the selection list. Repeat in other files. Remove unwanted entries before you continue.','选中文字后按 ⇧⌘P，将选区所在的整行加入「选择清单」。在其他文件中重复操作，移除不需要的条目。'),
      t('Choose Next to review the latest text at the selected line numbers. Check paths and file tree options. Copy prompt places readable text on the clipboard.','点「下一步」会读取这些行号对应的最新内容。核对路径和文件树选项后再点「复制提示词」，复制的文字在剪贴板中是明文。'),
      t('For one read by a paired client, choose Agent in the selection list instead. Always review its separate preview.','如需授权配对客户端读取一次，在选择清单中点 Agent，并另行核对分享预览。')
    ])],
    ['agent',t('One read with MCP','Agent 单次读取'),list([
      t('Select text, open its context menu and choose Share selection with Agent. For a group of ranges open Agent in the selection list. The status bar and ⌃⌥⌘A are also available.','选中内容后右键与 Agent 分享选区。多个行段可用多选清单里的 Agent。也可以从状态栏或 ⌃⌥⌘A 打开。'),
      t('Choose Codex TOML or MCP JSON. Merge the generated block into a trusted client’s configuration, keeping existing settings. The channel number is local and opens no web port. Reload the client if needed.','选 Codex TOML 或 MCP JSON，将生成的片段合并到可信客户端的配置，保留原设置。通道号仅用于本机，不开放网络端口。按需重新加载客户端。'),
      t('Choose Ready to pair, then Copy pairing prompt. Leave the sheet open, paste the prompt into the intended chat and send it. Return to the app and enter the eight digits from latchphrase_pair, including leading zeros. Never share the project password.','点击「已配置，开始配对」，再点「复制配对提示词」。保留面板，在目标对话中粘贴并发送提示词。回到应用输入 latchphrase_pair 返回的八位数字，开头的零也要输入。切勿发送项目密码。'),
      t('Choose the scope and review every page, including unsaved edits, strings and comments. Select a 30, 60 or 180 second limit and choose Allow one read. A client receives plaintext and can save or forward it.','选择分享范围，逐页核对预览，包括未保存的修改、字符串和注释。设置 30、60 或 180 秒的时限，再点「允许读取一次」。客户端会收到明文，也可能保存或转发。'),
      t('Choose Copy reading prompt and send it in the same chat before expiry. The client calls latchphrase_read. Keep the same client process running until it finishes.','在授权到期前点「复制读取提示词」，粘贴到同一对话中发送。客户端会调用 latchphrase_read。读取完成前请保持同一个客户端进程运行。'),
      t('Click a File or Excerpt badge or the stop control to revoke unused access. Locking also revokes it. A restarted client needs a fresh pairing.','点击文件树的全文或片段标记查看授权，也可点停止按钮撤销。锁定同样会撤销。客户端重启后需重新配对。')
    ])+fig('setup',t('Configure local MCP','配置本机 MCP'))+fig('pair',t('Pairing prompt','配对提示词'))+fig('agent',t('Review an Agent snapshot','核对分享快照'))],
    ['keys',t('Keyboard shortcuts','快捷键'),shortcutTables(t)]
  ]);
  doc(4,'SECURITY　/　04',t('Security FAQ','安全问答'),
    t('What Latchphrase 1.0.0 protects, what remains visible and what you control. Each answer links to the versioned source or specification.','Latchphrase 1.0.0 会保护什么，哪些信息仍然可见，哪些操作由你决定。每个答案都附有对应版本的源码或规格。'),
    faq.map(({id,title,answer,source,reference,route})=>[
      id,title,paragraph(answer)+'<div class="verify">'+a(id==='download'?store:base+route,
        id==='download'?'Mac App Store ↗':t('Related steps →','查看操作 →'))+
        a(github+'/blob/1.0.0/'+source,reference+' ↗')+'</div>'
    ]));
  const contact='<!--email_off-->'+a('mailto:'+mail,mail)+'<!--/email_off-->';
  doc(2,'HELP　/　02',t('Support','技术支持'),t('Help with Latchphrase on macOS 26 or later.','适用于 macOS 26 及以上版本的 Latchphrase。'),[
    ['contact',t('Contact the developer','联系开发者'),paragraph(t('Email PiperLiu at ','写信给开发者 PiperLiu，邮箱为 ')+contact+t('. Include your macOS and Latchphrase versions, the steps and what happened. For a non-sensitive bug you can also open a ', '。请附系统版本、应用版本、复现步骤和现象。没有隐私信息的问题也可以在 ')+a(github+'/issues','GitHub Issue')+t('.',' 中提交。'))+paragraph(t('For security issues, email privately first. Do not send passwords, keys, pairing codes, clipboard contents, private file names, projects or raw logs. Use invented text.','安全问题请先私下邮件联系。不要发送密码、密钥、配对码、剪贴板内容、私有文件名、项目或原始日志。请用虚构内容复现。'))],
    ['password',t('Forgot a password?','忘记密码怎么办？'),paragraph(t('There is no reset service. If you already enabled device unlock, try it on the same Mac. If it works, export an encrypted backup immediately with a new, separate password and verify it. An export password cannot be recovered.','没有服务器重置途径。已启用本机解锁的项目可以在原 Mac 上尝试验证身份。成功后立即用独立的新密码导出并验证备份。导出密码无法找回。'))],
    ['save',t('Save or import failed?','无法保存或导入？'),paragraph(t('Keep the app open. Free disk space, restore access to the destination and choose Retry. Import a smaller selection and review skipped items. Import does not protect files left in their original location.','保持应用打开，检查剩余空间和目标目录权限后点重试。尝试减少导入内容并检查跳过的条目。原位置的文件不受导入副本的加密保护。'))],
    ['mcp',t('Client cannot read?','客户端无法读取？'),paragraph(t('Check the app path and channel, keep the same client process running and verify the time remaining. If a connection failed after approval, the read may already be consumed. Revoke and pair again.','请核对应用路径与通道号，保持同一客户端进程运行，并检查有效期。授权后连接中断也可能消耗读取机会。撤销后重新配对。'))+paragraph(a(base+'guide/#agent',t('Pairing instructions','配对教程')))],
    ['distribution',t('Source and availability','源码与发行'),paragraph(a(store,'Mac App Store ↗')+t(' is the recommended installation channel when available. GitHub contains source for developers to compile locally. No unofficial packages are distributed.',' 是推荐的官方下载渠道。上架前或所在地区不支持时，商店链接可能无法打开。GitHub 只提供源码，供开发者自行编译。'))+paragraph(t('The source is distributed under the MIT license. Official Mac App Store builds launch free and may become paid downloads. The maintainer intends to keep the source open and retain store proceeds. ','源码以 MIT 许可发布。官方商店版首发免费，未来可能改为付费下载。维护者计划持续开放源码，商店收入归维护者。')+a(github+'/blob/main/CONTRIBUTING.md',t('Contribution terms','贡献约定')))]
  ]);
  doc(3,'PRIVACY　/　03',t('Privacy policy','隐私政策'),t('Effective December 14, 2026 · Latchphrase 1.0.0 for Mac and this website.','生效日期 2026 年 12 月 14 日 · 适用于 Mac 版 Latchphrase 1.0.0 及本网站。'),[
    ['app',t('What stays on your Mac','本机数据'),paragraph(t('PiperLiu does not collect personal data through the Mac App Store app. The app needs no account. It has no analytics, ad SDK, tracking, cloud sync or developer-operated recovery service. Both the store app and its upload helper lack network access.','PiperLiu 不通过 Mac App Store 应用收集个人数据。应用无需账号，没有统计、广告 SDK、跟踪、云同步或开发者托管的恢复服务。商店版主程序和上传辅助进程均无网络访问权限。'))+paragraph(t('The app reads files and folders you select to create encrypted local copies. Workspace contents are decrypted in memory. Project names you choose to display and optional password hints remain readable in the local catalog. Originals, exports and device backups remain under your control. Settings such as language and MCP channel stay local.','应用读取你选定的文件和目录以创建本机加密副本，工作区在内存中解密。你选择公开的项目名与可选密码提示在本机目录中可见。原件、导出包和设备备份由你管理。语言与 MCP 通道等偏好保存在本机。'))],
    ['auth',t('Device unlock','本机解锁'),paragraph(t('When enabled, a device-only Keychain item protects a project key. macOS handles Touch ID or Mac password verification. The app does not receive your fingerprint or Mac login password. Disable device unlock for the project to remove this convenience credential.','启用后，本机专用的钥匙串项目保护项目密钥。触控 ID 或 Mac 登录密码由 macOS 验证。应用不会获得你的指纹或 Mac 登录密码。关闭该项目的本机解锁可移除此凭据。'))],
    ['sharing',t('Copies, exports and MCP','复制、导出与 MCP'),paragraph(t('Clipboard actions can read or write selected content at your request. Other apps can read clipboard items. The app marks copies for the current Mac and attempts to clear its unchanged copy after 60 seconds or on lock. History tools may keep copies. Use separate channels for the message and key. You choose where encrypted exports go.','应用按你的操作读取或写入剪贴板。其他应用也可能读到其中的内容。应用为复制项设置仅限当前 Mac 的标记，并在 60 秒后或锁定时尝试清除仍未被替换的副本。历史工具可能另有留存。密文和密钥应分渠道发送。导出文件的位置由你决定。'))+paragraph(t('Optional MCP access starts off. A paired local process can obtain the one snapshot you approve, in plaintext, once. It can log or transmit that text under its own policy. Review its data practices before approving. Revocation only stops an unused read. We do not receive or control those copies.','可选 MCP 默认关闭。配对的本机进程可以读取一次你批准的明文快照。客户端可能依自身政策保存或转发文字，授权前请核对其数据处理方式。撤销仅能阻止尚未使用的读取。开发者不会收到或控制这些副本。'))],
    ['retention',t('Retention and deletion','留存与删除'),paragraph(t('Local projects stay in the app’s Application Support container until you remove their .latchvault files. Before removing local data, verify the backups you intend to keep, disable device unlock and quit the app. Manage originals, exports, clipboard histories and backups separately. File deletion cannot guarantee erasure from storage snapshots. We have no server copy to restore or delete.','本机项目保存在应用容器的 Application Support 目录中，直至你移除对应的 .latchvault 文件。清理前请验证要保留的备份，关闭本机解锁并退出应用。原件、导出包、剪贴板历史和备份需另行管理。删除文件不保证清除存储快照。我们没有可供恢复或删除的服务器副本。'))],
    ['site',t('Website and support','网站与支持'),paragraph(t('Opening a website uses your browser. Cloudflare delivers this site and may process IP addresses and request metadata to serve and secure it. We add no advertising or analytics trackers. The demos use sample text in the browser and do not access your clipboard or projects. Apple, GitHub and email providers apply their own policies when you use their services.','访问网站会使用浏览器。Cloudflare 提供网站托管，可能为交付和保护网站处理 IP 地址和请求元数据。我们不添加广告或分析跟踪器。演示仅在浏览器中处理示例文字，不读取剪贴板或项目。使用 Apple、GitHub 或邮件服务时，适用各自的隐私政策。'))+paragraph(t('If you email support, the developer receives your address and the information you choose to send. It is used to answer your request and retained only as needed for follow-up or legal obligations. For access, correction or deletion requests, contact ','发送支持邮件时，开发者会收到你的邮箱及你主动提供的信息，仅用于回复和必要的后续处理，或依法留存。如需查询、更正或删除，请联系 ')+contact+t('. Do not send secrets.','。请勿发送秘密。'))+paragraph(a('https://www.cloudflare.com/privacypolicy/',t('Cloudflare privacy policy','Cloudflare 隐私政策')))]
  ]);
}
save('index.html','<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Latchphrase · Encrypted notes for Mac · Mac 加密笔记</title><meta name="description" content="Latchphrase is an open-source Mac app for encrypted notes, files and local MCP sharing. Latchphrase 是开源的 Mac 本机加密工作区。"><link rel="canonical" href="'+origin+'/"><link rel="alternate" hreflang="en" href="'+origin+'/en/"><link rel="alternate" hreflang="zh-Hans" href="'+origin+'/zh/"><link rel="alternate" hreflang="x-default" href="'+origin+'/"><meta property="og:title" content="Latchphrase for Mac"><meta property="og:description" content="Encrypted notes, files and one-read MCP access."><meta property="og:image" content="'+origin+'/assets/en-share.png"><meta property="og:url" content="'+origin+'/"><meta property="og:type" content="website"><link rel="icon" href="/assets/icon.png"><link rel="stylesheet" href="/assets/main.css"><script defer src="/assets/locale.js"></script></head><body><main class="wrap doc"><h1>Latchphrase</h1><p>Encrypted notes and files on Mac.</p><nav><a href="/en/" hreflang="en">English</a><a href="/zh/" lang="zh-Hans" hreflang="zh-Hans">简体中文</a></nav></main></body></html>');
save('assets/locale.js',"location.replace((navigator.language || '').startsWith('zh') ? '/zh/' : '/en/');\n");
save('404.html','<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><link rel="stylesheet" href="/assets/main.css"><meta name="robots" content="noindex"><title>404 · Latchphrase</title><main class="wrap doc"><h1>404</h1><a href="/en/">English homepage</a> · <a lang="zh-Hans" href="/zh/">中文首页</a></main></html>');
save('robots.txt','User-agent: OAI-SearchBot\nAllow: /\n\nUser-agent: *\nAllow: /\nSitemap: '+origin+'/sitemap.xml\n');
save('sitemap.xml',sitemap(pages));
// A short human-readable index of first-party references, independent of search indexing.
const refs = ['# Latchphrase', '',
  '> Open-source encrypted notes, files and text editing on Apple silicon with macOS 26 or later. 本机加密笔记、文件与代码编辑。',
  '', 'Version 1.0.0 was submitted for Mac App Store review on December 14, 2026. Availability depends on Apple and the storefront. The official distribution channel is the Mac App Store. GitHub releases contain source only.',
  '', '- [Mac App Store](' + store + ')', '- [Source 1.0.0](' + github + '/tree/1.0.0)',
  '- [MIT license](' + github + '/blob/1.0.0/LICENSE)', '- [Security limits](' + github + '/blob/1.0.0/spec/security.md)'
];
for (const lang of ['en','zh']) {
  const t = (a,b) => lang === 'en' ? a : b;
  const base = origin + '/' + lang + '/';
  refs.push('', '## ' + t('English','简体中文'), '');
  const titles = t(['Product and demos','Guide and keyboard shortcuts','Support','Privacy policy','Security FAQ'],
                   ['产品和演示','使用指南与快捷键','技术支持','隐私政策','安全问答']);
  for(const [i,p] of pages.entries()) refs.push('- [' + titles[i] + '](' + base + p + ')');
  for (const [section, name] of [
    ['navigate', t('Files and search', '文件树与搜索')], ['unlock', t('Device unlock', '本机解锁')],
    ['backup', t('Backups', '备份恢复')], ['copy', t('Clipboard encryption', '剪贴板加密')],
    ['selections', t('Text selections', '跨文件收集')], ['agent', t('MCP pairing', 'MCP 配对')],
    ['keys', t('Keyboard shortcuts', '快捷键')]
  ]) refs.push('- [' + name + '](' + base + 'guide/#' + section + ')');
  for (const q of questions(t)) refs.push('- [' + q.title + '](' + base + 'security/#' + q.id + ')');
}
save('llms.txt',refs.join('\n')+'\n');
save('_headers',"/*\n  Content-Security-Policy: default-src 'none'; img-src 'self'; style-src 'self'; script-src 'self'; connect-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\n  Referrer-Policy: no-referrer\n  X-Content-Type-Options: nosniff\n  Permissions-Policy: microphone=(), camera=(), geolocation=(), clipboard-read=(), clipboard-write=()\n  X-Frame-Options: DENY\n");
