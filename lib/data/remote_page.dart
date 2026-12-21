const remotePage = r'''
<!doctype html>
<html lang="pt-BR">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#080808">
<meta name="referrer" content="no-referrer">
<title>Sabuflix · Controle remoto</title>
<style>
@font-face{font-family:Montserrat;src:url('/Montserrat-300.ttf');font-weight:300;font-display:swap}
@font-face{font-family:Montserrat;src:url('/Montserrat-500.ttf');font-weight:500;font-display:swap}
@font-face{font-family:Montserrat;src:url('/Montserrat-600.ttf');font-weight:600;font-display:swap}
*{box-sizing:border-box}
body{margin:0;background:#080808;color:#f5f5f5;font:500 14px Montserrat,system-ui,sans-serif;color-scheme:dark}
main{width:min(100%,560px);position:relative;margin:auto;padding:0 20px max(24px,env(safe-area-inset-bottom))}
header,.line,.controls,.volume,button,small,figure,strong{display:flex;align-items:center;justify-content:space-between}
header{height:68px;position:absolute;inset:env(safe-area-inset-top) 20px auto;z-index:1}
strong{font-size:13px;font-weight:600;letter-spacing:.28em;gap:7px}
small{gap:8px;font-size:12px}
svg{width:24px;height:24px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
small svg{width:18px}
figure{margin:0 -20px;position:relative;background:#181818;overflow:hidden;
height:clamp(224px,46svh,448px);justify-content:center}
figure svg{width:56px;height:56px;color:#666668;stroke-width:1.1}
img,figure:after{position:absolute;inset:0;object-fit:cover;object-position:60% 40%;width:100%;height:100%}
figure:after{content:'';background:linear-gradient(#080808aa,transparent 35%,#080808cc 72%,#080808)}
h1{font:300 clamp(26px,8.4vw,38px)/1.08 Montserrat,sans-serif;letter-spacing:.12em;text-transform:uppercase;
position:relative;margin:-64px 0 12px;overflow-wrap:anywhere}
h1.long{font-size:clamp(21px,6vw,30px)}
p{position:relative;margin:0;color:#9a9a9a;font-size:13px}
fieldset{padding:0;border:0;margin:12px 0 0;min-width:0}
fieldset:disabled{opacity:.5}
input{display:block;margin:0;width:100%;min-width:0;appearance:none;height:44px;
background:linear-gradient(to right,var(--fill,#f5f5f5) var(--p,0%),#ffffff40 var(--p,0%)) center/100% 4px no-repeat;cursor:pointer}
input::-webkit-slider-thumb{appearance:none;width:14px;height:14px;border-radius:50%;background:var(--fill,#f5f5f5)}
input::-moz-range-thumb{width:14px;height:14px;border:0;background:var(--fill,#f5f5f5)}
.line{font-size:13px;color:#f5f5f5;margin-top:-6px;font-variant-numeric:tabular-nums}
.controls{max-width:312px;margin:clamp(16px,4svh,40px) auto}
button{color:inherit;background:none;border:none;justify-content:center;min-width:48px;min-height:48px;
padding:0;touch-action:manipulation;cursor:pointer;border-radius:50%;-webkit-tap-highlight-color:transparent}
button:active{background:#ffffff15;transform:scale(.96)}
.controls button{width:64px;height:64px;position:relative}
.controls svg{width:36px;height:36px;stroke-width:1.5}
.controls span{position:absolute;font:600 13px Montserrat;top:24px}
#toggle{width:80px;height:80px}
#toggle svg{width:54px;height:54px;fill:currentColor;stroke:none}
.volume{gap:8px;margin-inline:-8px}
.volume svg{width:22px}
@media(orientation:landscape) and (max-height:520px){
main{width:min(96%,900px);display:grid;grid-template-columns:40% 1fr;column-gap:28px}
header{position:static;grid-column:1/-1;height:52px}figure{max-height:40vh;margin:0;border-radius:6px}
fieldset{grid-column:2;grid-row:2/5;margin:0}h1,h1.long{margin:12px 0 4px;font-size:18px}
.controls{margin:8px auto}#toggle{width:64px;height:64px}}
</style>
<main>
<header><strong><svg viewBox="0 0 28 28" aria-hidden="true">
<path stroke-width="2.1" d="M21 8.5C19.3 6.5 16.8 5.2 14 5.2C9.1 5.2 5.2 9.1 5.2 14C5.2 18.9 9.1 22.8 14 22.8C17.2 22.8 20 21.1 21.6 18.6"/>
<path d="M10.8 11.4C10.8 10.1 12.1 9.2 14 9.2C15.8 9.2 17 10 17 11.2C17 12.6 15.4 13.2 13.7 13.7C11.9 14.3 10.6 15 10.6 16.6C10.6 18 12 18.8 14 18.8C15.9 18.8 17.2 17.9 17.3 16.5"/>
</svg>SABUFLIX</strong><small><svg viewBox="0 0 24 24"><rect x="2" y="3" width="20" height="14" rx="2"/><path d="M12 17v4m-5 0h10"/></svg><span id="link">Conectando…</span></small></header>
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
 q('h1').classList.toggle('long',s.title.length>16);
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
