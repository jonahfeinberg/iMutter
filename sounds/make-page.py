# Puts the sounds from wav/ into one page: python3 make-page.py
import base64,json,struct,os
d=os.path.expanduser("~/Files/Projects/iMutter/sounds/")
soft=[("murmur","Murmur","A tiny closed-mouth hum, like a mutter."),("pillow","Pillow","A low, padded thump."),("moon","Moon","One round note that fades in."),("cloud","Cloud","A low chord that drifts up slowly."),("cotton","Cotton","Two muffled notes."),("dew","Dew","One very small drop."),("hush","Hush","Just air, no note at all."),("feather","Feather","Two light brush strokes.")]
info=soft+[("bubble","Bubble","A bubble swells up with a hint of glass. Stop lets it sink."),("droplet","Droplet","Two clean drops into still water."),("pop","Pop","A tiny soap bubble pop. Very short."),("marble","Marble","Two glass marbles touching."),("felt","Felt piano","Two soft, warm piano notes."),("kalimba","Kalimba","Small metal tines, bright and round."),("breath","Breath","A quiet breath in, then out."),("halo","Halo","A warm chord that blooms."),("wood","Wood","Two light knocks on wood."),("velvet","Velvet","Mellow electric piano."),("latch","Latch","A crisp click, like a good switch."),("harp","Harp","A quick little run of strings.")]
def load(f):
    b=open(d+"wav/"+f+".wav","rb").read(); s=struct.unpack("<%dh"%((len(b)-44)//2),b[44:])[::2]
    n=26; step=int(48000*.42/n); return base64.b64encode(b).decode(),[round(max(map(abs,s[i*step:(i+1)*step] or [0]))/26000,3) for i in range(n)]
data=[]
for k,name,about in info:
    a,w=load(k+"-start"); b,v=load(k+"-stop"); data.append(dict(id=k,soft=k in dict((x[0],1) for x in soft),name=name,about=about,start=a,stop=b,w=w,v=v))
html='''<!DOCTYPE html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>iMutter sounds</title>
<style>
:root{--ink:#0c1b2e;--faint:#54647a;--blue:#0a6cff;--line:#e1e8f1;--card:#f4f7fb}
*{box-sizing:border-box}body{margin:0;background:#fff;color:var(--ink);font:15px/1.45 -apple-system,system-ui,sans-serif;-webkit-user-select:none;user-select:none}
button{font:inherit;color:inherit;border:0;background:none;cursor:pointer}:focus-visible{outline:3px solid #0a6cff66;outline-offset:2px}
.top{position:sticky;top:0;z-index:2;padding:26px 28px 24px;background:radial-gradient(90% 130% at 40% 20%,#f4fbff,transparent 70%),linear-gradient(120deg,#d6f0ff,#8ccbff 65%,#4fa4ff);display:flex;gap:26px;align-items:center;flex-wrap:wrap}
h1{font-size:30px;line-height:1.1;letter-spacing:-.02em;margin:0 0 6px;color:#052b6b}.top p{margin:0;color:#0b346f;max-width:44ch}
.top>div:first-child{flex:1 1 280px}
#key{width:min(290px,100%);height:74px;border-radius:17px;background:#fff;color:#052b6b;font-weight:600;font-size:17px;box-shadow:0 7px 16px #052b6b33;transition:transform .12s,box-shadow .12s,background .12s;touch-action:none}
#key.on{background:var(--blue);color:#fff;transform:translateY(4px);box-shadow:0 2px 4px #052b6b33}
main{max-width:1060px;margin:0 auto;padding:26px 28px 110px;display:grid;grid-template-columns:repeat(auto-fill,minmax(290px,1fr));gap:12px}
.c{background:var(--card);border-radius:15px;padding:16px 17px 14px;border:1.5px solid transparent;cursor:pointer;transition:background .15s,border-color .15s}
.c.sel{background:#e9f2ff;border-color:var(--blue)}.h{display:flex;justify-content:space-between;align-items:center}
.c h2{font-size:17px;margin:0;letter-spacing:-.01em}.c p{margin:2px 0 12px;color:var(--faint);font-size:13.5px;min-height:38px}
.star{width:34px;height:34px;margin:-6px -8px -6px 0;border-radius:50%}.star svg{width:21px;display:block;margin:auto;fill:none;stroke:#7d90a8;stroke-width:1.7}.star[aria-pressed=true] svg{fill:var(--blue);stroke:var(--blue)}
.wave{display:flex;align-items:center;gap:3px;height:50px;margin-bottom:12px}.wave i{flex:1;border-radius:3px;background:#a9cfff;min-height:3px}.wave i.lit{background:var(--blue)}
h3{grid-column:1/-1;font-size:20px;letter-spacing:-.015em;margin:20px 0 2px}h3:first-child{margin-top:0}
.v{display:flex;align-items:center;gap:10px;margin-top:13px;font-size:13.5px;color:var(--faint);cursor:default}.v input{flex:1;min-width:0;accent-color:var(--blue);height:22px;cursor:pointer}.v output{width:40px;text-align:right;color:var(--ink);font-variant-numeric:tabular-nums}
.b{display:flex;gap:7px}.b button{flex:1;height:34px;border-radius:17px;background:#0a6cff1a;color:#0059db;font-weight:500;font-size:13.5px}.b button:hover{background:#0a6cff2b}
.foot{position:fixed;bottom:0;left:0;right:0;background:#fff;border-top:1px solid var(--line);padding:13px 28px;display:flex;gap:14px;align-items:center;justify-content:center}
.foot span{color:var(--faint)}.foot button{background:var(--blue);color:#fff;font-weight:600;border-radius:19px;height:38px;padding:0 20px}.foot button:disabled{opacity:.4;cursor:default}
</style>
<div class="top"><div><h1>Pick iMutter’s sound</h1><p>Choose one below, set its volume, then hold the key like you’re really talking. You’ll hear start when you press and stop when you let go.</p></div><button id="key">Hold to try <span id="nm"></span></button></div>
<main id="m"></main><div class="foot"><span id="t" aria-live="polite">Star the ones you like</span><button id="cp" disabled>Copy my picks</button></div>
<script>
const D=__DATA__;let sel=D[0],ctx,mem={};try{mem=JSON.parse(localStorage.imutter||'{}')}catch{}const fav=new Set(mem.fav||[]),vol=mem.vol||{};const V=d=>vol[d.id]??70;function save(){try{localStorage.imutter=JSON.stringify({fav:[...fav],vol})}catch{}const l=[...fav].map(n=>{const d=D.find(x=>x.name==n);return n+' at '+V(d)+'%'}).join(', ');$('t').textContent=fav.size?'Your picks: '+l:'Star the ones you like';$('cp').disabled=!fav.size;return l}const buf={};
const $=i=>document.getElementById(i);
async function get(d,k){const id=d.id+k;if(!buf[id]){const b=Uint8Array.from(atob(d[k]),c=>c.charCodeAt(0));buf[id]=await ctx.decodeAudioData(b.buffer)}return buf[id]}
async function play(d,k){ctx=ctx||new AudioContext();if(ctx.state!="running")await ctx.resume();const b=await get(d,k),s=ctx.createBufferSource();s.buffer=b;g=ctx.createGain();g.gain.value=1.8*Math.pow(V(d)/100,1.7);s.connect(g).connect(ctx.destination);s.start();wave(d,k,true)}
function wave(d,k,go){const w=document.querySelector("#"+d.id+" .wave"),v=k=="start"?d.w:d.v;w.innerHTML=v.map(x=>`<i style="height:${6+x*94}%"></i>`).join("");if(go)[...w.children].forEach((e,i)=>{setTimeout(()=>e.classList.add("lit"),i*16);setTimeout(()=>e.classList.remove("lit"),i*16+170)})}
function pick(d){sel=d;document.querySelectorAll(".c").forEach(c=>c.classList.toggle("sel",c.id==d.id));$("nm").textContent=d.name}
let group;D.forEach(d=>{if(group!==d.soft){group=d.soft;const h=document.createElement('h3');h.textContent=d.soft?'Softer':'Brighter';$('m').append(h)}const c=document.createElement("section");c.className="c";c.id=d.id;c.innerHTML=`<div class="h"><h2>${d.name}</h2><button class="star" aria-pressed="${fav.has(d.name)}" aria-label="Star ${d.name}"><svg viewBox="0 0 24 24"><path stroke-linejoin="round" d="M12 3.2l2.7 5.6 6.1.8-4.5 4.2 1.1 6.1L12 17l-5.4 2.9 1.1-6.1L3.2 9.6l6.1-.8z"/></svg></button></div><p>${d.about}</p><div class="wave"></div><div class="b"><button data-k="start">Start</button><button data-k="stop">Stop</button><button data-k="both">Both</button></div><label class="v">Volume<input type="range" min="0" max="100" step="5" value="${V(d)}" aria-label="${d.name} volume"><output>${V(d)}%</output></label>`;const r=c.querySelector("input");r.oninput=()=>{vol[d.id]=+r.value;c.querySelector("output").textContent=r.value+"%";save()};r.onchange=()=>{pick(d);play(d,"start")};
c.onclick=e=>{if(e.target.closest('.v'))return;pick(d);const s=e.target.closest(".star");if(s){fav.has(d.name)?fav.delete(d.name):fav.add(d.name);s.setAttribute("aria-pressed",fav.has(d.name));save();return}
const k=e.target.dataset&&e.target.dataset.k;if(k&&k!="both")play(d,k);else{play(d,"start");setTimeout(()=>play(d,"stop"),850)}};$("m").append(c);wave(d,"start")});pick(sel);save();
const K=$("key");let held=false;function down(){if(held)return;held=true;K.classList.add("on");play(sel,"start")}function up(){if(!held)return;held=false;K.classList.remove("on");play(sel,"stop")}
K.onpointerdown=e=>{K.setPointerCapture(e.pointerId);down()};K.onpointerup=K.onpointercancel=up;K.onkeydown=e=>{if(e.key==" "||e.key=="Enter"){e.preventDefault();down()}};K.onkeyup=up;
$("cp").onclick=async()=>{const s="My sound picks: "+save();try{await navigator.clipboard.writeText(s);$("cp").textContent="Copied"}catch{$("t").textContent=s}setTimeout(()=>$("cp").textContent="Copy my picks",1500)};
</script></html>'''
open(d+"pick-a-sound.html","w").write(html.replace("__DATA__",json.dumps(data)))
