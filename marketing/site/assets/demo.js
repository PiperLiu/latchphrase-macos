// Static, synthetic demonstrations. No clipboard, MCP host, storage, or network access.
'use strict';
const zh = document.documentElement.lang.startsWith('zh');
const t = (en, cn) => zh ? cn : en;
const $ = selector => document.querySelector(selector);
const show = (root, id) => {
  root.querySelectorAll('[data-page]').forEach(p => p.hidden = p.dataset.page !== id);
  root.querySelectorAll('[data-switch]').forEach(b => b.setAttribute('aria-pressed', String(b.dataset.switch === id)));
};
const state = {kind:'save', step:0, generation:0};
let timer;
const sample=t('Orion rises above the lighthouse at 19:20.', '19:20，猎户座从灯塔上空升起。');
const code = 'let symbol_1 = 32\nlet symbol_2 = symbol_1 > 15';
const output=(status,line,label,revocable=false)=>{
  $('#phase').textContent = status;
  $('#result').textContent = line;
  $('#step').textContent = label || t('Done', '完成');
  $('#step').disabled = !label;
  $('#revoke').hidden = !revocable;
};
function reset(){
  state.step=0; state.generation++;clearInterval(timer);
  if(state.kind==='agent')output('MCP · OFF',t('Available files  0\nApproved reads   0\n\nNo client connected.','可浏览文件  0\n已批准读取  0\n\n尚未连接客户端。'),t('Simulate pairing','模拟配对'));
  else output(state.kind==='save'?'EDITOR · RAM':'SELECTION · RAM',sample,state.kind==='save'?t('Encrypt sample','加密示例'):t('Seal message','生成密文'));
}
async function seal() {
  const n=++state.generation;
  const clipboard=state.kind==='copy';
  $('#step').disabled=true;
  try {
    const iv=crypto.getRandomValues(new Uint8Array(12));
    const key=await crypto.subtle.generateKey({name:'AES-GCM',length:256},false,['encrypt','decrypt']);
    const body=await crypto.subtle.encrypt({name:'AES-GCM',iv},key,new TextEncoder().encode(sample));
    if(n!==state.generation)return;
    const blob=btoa(String.fromCharCode(...iv,...new Uint8Array(body)));
    output(clipboard?'A · CIPHERTEXT':'AES-256-GCM · SEALED',blob+'\n\n'+(clipboard?t('B · A separate key stays in this tab.','B · 独立密钥留在此标签页内。'):t('Fresh nonce · authentication tag included','随机 nonce · 含认证标签')),clipboard?t('Decrypt with separate key','用独立密钥解密'):t('Verify & open','验证并打开'));
    state.step=1;
    state.open=async()=>{
      const original=await crypto.subtle.decrypt({name:'AES-GCM',iv},key,body);
      if(n!==state.generation)return;
      output('VERIFIED · RAM',new TextDecoder().decode(original),t('Run again','再试一次'));
      state.step=2;state.open=null;
    };
  }catch{if(n===state.generation)output('WEB CRYPTO',t('Open the HTTPS site in a browser that supports Web Crypto.','请用支持 Web Crypto 的浏览器打开 HTTPS 网站。'),null)}
}
function stop(status){
  clearInterval(timer);state.step=3;
  output('MCP · '+status,t('Available reads  0\nThis snapshot is no longer available.','剩余读取  0\n此快照已失效。'),t('Start again','重新配对'));
}
$('#step').onclick=async()=>{
  if(state.kind!=='agent'){
    if(!state.step)await seal();
    else if(state.step===1)await state.open();
    else reset();
    return;
  }
  if(state.step===0){
    state.step=1;output('MCP · PREVIEW',t('Simulated pairing complete. Review this excerpt.\n\n','已模拟配对。核对下面的片段。\n\n')+code,t('Allow one read','允许读取一次'),true);
  }else if(state.step===1){
    state.step=2;
    const until=performance.now()+60000;state.until=until;
    const tick=()=>{
      const secs=Math.ceil((until-performance.now())/1000);
      if(secs<=0){stop('EXPIRED');return}
      output('MCP · '+secs+' s',t('Approved snapshot · 1 read left\n\n','快照已授权 · 剩余 1 次读取\n\n')+code,t('Simulate read','模拟读取'),true);
    };
    timer=setInterval(tick,400);tick();
  }else if(state.step===2){
    if(performance.now()>=state.until){stop('EXPIRED');return}
    state.step=3;clearInterval(timer);
    output('MCP · 0 / 1',t('Client received plaintext. No second read.\n\n','客户端已收到明文，无法再次读取。\n\n')+code,t('Pair again','重新配对'));
  }else reset();
};
$('#revoke').onclick=()=>stop('REVOKED');
$('#reset').onclick=()=>{state.open=null;reset()};
document.querySelectorAll('[data-switch]').forEach(b=>b.onclick=()=>{
  const root=b.closest('[data-tabs]');show(root,b.dataset.switch);
  if(root.id==='demo'){state.kind=b.dataset.switch;state.open=null;reset()}
});
reset();
