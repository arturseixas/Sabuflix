const remotePage = r'''
<!doctype html>
<html lang="pt-BR">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#101113">
<meta name="referrer" content="no-referrer">
<title>Sabuflix · Controle remoto</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#101113;color:#f6f7f8;font:16px system-ui,sans-serif;color-scheme:dark}
main{width:min(100%,480px);margin:auto;padding:0 6vw 24px;padding-inline:min(6vw,28px);
padding-top:env(safe-area-inset-top);padding-bottom:max(24px,env(safe-area-inset-bottom))}
header,.line,.controls,.volume,button,small,figure{display:flex;align-items:center;justify-content:space-between}
header{height:clamp(64px,11svh,92px)}
strong{font-size:23px;font-weight:650;letter-spacing:-1.2px}
small{gap:8px;color:#bfc3c7;font-size:13px}
svg{width:24px;height:24px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
small svg{width:18px;color:#a4ebcd}
figure{margin:0;position:relative;background:#212427;border-radius:16px;overflow:hidden;
aspect-ratio:16/9;max-height:30svh;width:100%;justify-content:center}
figure svg{width:56px;height:56px;color:#899296;stroke-width:1.1}
img{position:absolute;inset:0;object-fit:cover;width:100%;height:100%}
h1{font-size:clamp(23px,6.6vw,30px);font-weight:600;letter-spacing:-.7px;line-height:1.18;
margin:clamp(20px,4svh,36px) 0 4px;overflow-wrap:anywhere}
p{margin:0;color:#aeb4bc;font-size:14px}
fieldset{padding:0;border:0;margin:12px 0 0;min-width:0}
fieldset:disabled{opacity:.5}
input{display:block;margin:0;width:100%;min-width:0;appearance:none;height:44px;
background:linear-gradient(to right,var(--fill,#a4ebcd) var(--p,0%),#404347 var(--p,0%)) center/100% 4px no-repeat;cursor:pointer}
input::-webkit-slider-thumb{appearance:none;width:14px;height:14px;border-radius:50%;background:var(--fill,#a4ebcd)}
input::-moz-range-thumb{width:14px;height:14px;border:0;background:var(--fill,#a4ebcd)}
.line{font-size:13px;color:#c1c6cb;margin-top:-6px;font-variant-numeric:tabular-nums}
.controls{max-width:312px;margin:clamp(16px,4svh,40px) auto}
button{color:inherit;background:none;border:none;justify-content:center;min-width:48px;min-height:48px;
padding:0;touch-action:manipulation;cursor:pointer;border-radius:50%;-webkit-tap-highlight-color:transparent}
button:active{background:#ffffff15;transform:scale(.96)}
.controls button{width:64px;height:64px;position:relative}
.controls svg{width:36px;height:36px;stroke-width:1.5}
.controls span{position:absolute;font:600 13px system-ui;top:24px}
#toggle{background:#a4ebcd;color:#101714;width:80px;height:80px}
#toggle svg{fill:currentColor;stroke:none}
.volume{gap:8px;--fill:#e1e4e7;margin-inline:-8px}
.volume svg{width:22px}
@media(orientation:landscape) and (max-height:520px){
main{width:min(96%,900px);display:grid;grid-template-columns:40% 1fr;column-gap:28px}
header{grid-column:1/-1;height:52px}figure{max-height:40vh}
fieldset{grid-column:2;grid-row:2/5;margin:0}h1{margin:12px 0 4px;font-size:20px}
.controls{margin:8px auto}#toggle{width:64px;height:64px}}
</style>
<main>
<header><strong>Sabuflix</strong><small><svg viewBox="0 0 24 24"><rect x="2" y="3" width="20" height="14" rx="2"/><path d="M12 17v4m-5 0h10"/></svg><span id="link">Conectando…</span></small></header>
<figure><svg viewBox="0 0 24 24"><rect x="2" y="4" width="20" height="16" rx="2"/><path d="M6 4v16M18 4v16M2 9h4m12 0h4M2 15h4m12 0h4"/></svg><img hidden alt=""></figure>
<h1>Controle remoto</h1>
<p role="status">Aguardando o player…</p>
<fieldset disabled>
<input id="seek" type="range" aria-label="Posição no vídeo" value="0">
<div class="line"><time>0:00</time><time>–:––</time></div>
<div class="controls">
<button id="back" aria-label="Voltar 10 segundos"><svg viewBox="0 0 24 24"><path d="M11 1 7 4l4 3M7 4h6a9 9 0 1 1-9 6"/></svg><span>10</span></button>
<button id="toggle" aria-label="Reproduzir"><svg viewBox="0 0 24 24"><path/></svg></button>
<button id="next" aria-label="Avançar 10 segundos"><svg viewBox="0 0 24 24"><path transform="translate(24 0) scale(-1 1)" d="M11 1 7 4l4 3M7 4h6a9 9 0 1 1-9 6"/></svg><span>10</span></button>
</div>
<div class="volume">
<button id="down" aria-label="Diminuir volume"><svg viewBox="0 0 24 24"><path d="M4 9h4l5-4v14l-5-4H4zM17 10q2 2 0 4"/></svg></button>
<input id="volume" type="range" aria-label="Volume" value="0">
<button id="up" aria-label="Aumentar volume"><svg viewBox="0 0 24 24"><path d="M2 9h4l5-4v14l-5-4H2zM15 9q3 3 0 6M18 5q7 7 0 14"/></svg></button>
</div>
</fieldset>
</main>
<script>
const q=s=>document.querySelector(s), statusLine=q('p'), art=q('img'), seek=q('#seek'), vol=q('#volume');
const clock=n=>[...(n>=3600?[Math.floor(n/3600)]:[]),Math.floor(n/60)%60,n%60]
 .map((v,i)=>i?String(v).padStart(2,'0'):v).join(':');
const token=location.hash.slice(1);
let timer;
function paint(el){
 el.style.setProperty('--p',100*el.value/Math.max(1,el.max||100)+'%');
 el.setAttribute('aria-valuetext',el===seek?clock(+el.value):el.value+'%');
 if(el===seek)q('time').textContent=clock(+el.value);
}
art.onerror=()=>art.hidden=true;
art.onload=()=>art.hidden=false;
function render(s){
 q('fieldset').disabled=false;
 q('#link').textContent='Windows';
 q('h1').textContent=s.title;
 if(/^https:\/\//i.test(s.art)&&art.getAttribute('src')!==s.art)art.src=s.art;
 statusLine.textContent=s.playing?'Em reprodução':'Pausado';
 q('#toggle').ariaLabel=s.playing?'Pausar':'Reproduzir';
 q('#toggle path').setAttribute('d',s.playing?'M6 4h4v16H6zM14 4h4v16h-4z':'M6 3v18l15-9z');
 if(!seek.drag){
  seek.disabled=!s.duration;seek.max=s.duration;seek.value=s.position;paint(seek);
  q('time:last-child').textContent=s.duration?clock(s.duration):'–:––';
 }
 if(!vol.drag){vol.value=s.volume;paint(vol)}
}
async function post(action){
 const abort=new AbortController(),limit=setTimeout(()=>abort.abort(),4500);
 try{
  const r=await fetch('/'+action,{method:'POST',headers:{Authorization:'Bearer '+token},signal:abort.signal});
  if(!r.ok)throw Error(String(r.status));
  if(action==='state')render(await r.json());
 }finally{clearTimeout(limit)}
}
let queue=Promise.resolve();
function refresh(action){
 clearTimeout(timer);
 queue=queue.then(async()=>{
  if(action)await post(action);
  await post('state');
 }).catch(e=>{
  q('fieldset').disabled=true;
  q('#link').textContent='Sem conexão';
  statusLine.textContent=e.message==='403'?'Escaneie o novo código no computador.':'Confira o Wi-Fi e mantenha o player aberto.';
 }).finally(()=>{
  clearTimeout(timer);
  if(!document.hidden)timer=setTimeout(()=>refresh(),1200);
 });
}
document.querySelectorAll('button').forEach(b=>b.onclick=()=>refresh(b.id));
for(const el of [seek,vol]){
 el.oninput=()=>{el.drag=true;paint(el)};
 el.onchange=()=>{el.drag=false;refresh(el.id+'/'+el.value)};
 el.onpointercancel=el.onblur=()=>el.drag=false;
}
document.onvisibilitychange=()=>{if(!document.hidden)refresh()};
refresh();
</script></html>
''';
