(()=>{
const $=(s,p=document)=>p.querySelector(s),all=(s,p=document)=>[...p.querySelectorAll(s)],zh=document.documentElement.lang.startsWith("zh"),motion=matchMedia("(prefers-reduced-motion: reduce)")
const plans={
ideas:[[0,'idle'],[1.1,'press'],[1.42,'listen'],[4.45,'finish'],[5,'work'],[6.1,'result']],
mini:[[0,'idle'],[.92,'press'],[1.2,'listen'],[3.3,'finish'],[3.85,'work'],[4.45,'insert'],[5.45,'send'],[6,'result']],
reply:[[0,'idle'],[1.13,'press'],[1.43,'listen'],[4.35,'finish'],[4.95,'work'],[5.65,'insert'],[6.9,'send'],[7.45,'result']],
translate:[[0,'idle'],[.85,'press'],[1.2,'hold'],[3.65,'swipe'],[4.35,'release'],[5.15,'work'],[5.9,'insert'],[6.95,'send'],[7.5,'result']],
note:[[0,'idle'],[.4,'key'],[.85,'press'],[1.3,'listen'],[3.45,'finish'],[3.95,'work'],[4.55,'result']],
mac:[[0,'idle'],[.5,'key'],[1,'press'],[1.5,'listen'],[4.5,'finish'],[5.05,'work'],[5.9,'result']]
}
const scenes=all('.demo').map(el=>({el,devices:all('.device',el),time:0,paused:false,reduced:motion.matches}))
let active=null,raf=0,previous=0
function draw(d,t){
 const kind=d.dataset.kind
 let phase='result'
 if(t>=0)for(const [at,value] of plans[kind]||plans.mac)if(t>=at)phase=value
 if(d.dataset.phase!==phase)d.dataset.phase=phase
 const zoom=t<0?0:Math.min(1,Math.max(0,(t-.5)/1.45),Math.max(0,(7.8-t)/1.8))
 const amount=zoom*zoom*(3-2*zoom)
 d.style.transform='rotate('+ (kind==='ideas'?-3+amount*2:0)+'deg) scale('+(1+.037*amount)+')'
 const result=$('.entered',d)||$('.written span',d)
 let a=phase==='insert'?(t-(kind==='mini'?4.45:kind==='translate'?5.9:5.65))/.32:phase==='result'&&t>=0&&!d.classList.contains('phone')?(t-(kind==='note'?4.55:5.9))/.38:1
 result.style.opacity=Math.min(1,a);result.style.transform='translateY('+Math.max(0,5-5*a)+'px)'
 if(phase==='press'||phase==='finish'||phase==='send'){
 const start=plans[kind]?.find(a=>a[1]===phase)?.[0]
 if(start!==undefined)d.style.setProperty('--tap',Math.sin(Math.min(1,(t-start)/(phase==='press'?.3:.55))*Math.PI))
 }
 if(kind==='translate'){
 const f=phase==='release'?1:phase==='swipe'?Math.min(1,(t-3.65)/.7):0
 d.style.setProperty('--slide',String(f*f*(3-2*f)))
 if($('.work span',d).textContent!=='Translating')$('.work span',d).textContent='Translating'
 }
 if(phase==='listen'||phase==='hold'||phase==='swipe'||phase==='release'||phase==='finish'){
 const clock=$('.clock',d)
 if(clock)clock.textContent='0:0'+Math.max(0,Math.floor(t-1.2))
 all('.wave i',d).forEach((q,i)=>q.style.transform='scaleY('+(0.64+0.36*Math.sin(13*t+i*1.6))+')')
 }
 if(d.classList.contains('mac'))$('.written i',d).style.opacity=phase==='idle'||phase==='key'?String(Math.floor(4*t)%2):'1'
}
function render(s){
 const duo=s.devices.length===2,step=duo?8.3:9.9,time=s.time%(step*s.devices.length)
 s.devices.forEach((d,i)=>draw(d,s.reduced?-1:Math.floor(time/step)===i?time%step:i===1?0:-1))

 const phase=s.devices[0].dataset.phase, n=['swipe','release'].includes(phase)?1:['work','insert'].includes(phase)?2:['send','result'].includes(phase)?3:0
 all('.steps li',s.el).forEach((li,i)=>li.classList.toggle('now',n===i))
 if(duo){
 const d=s.devices[s.reduced?0:Math.floor(time/step)],p=d.dataset.phase,phone=d.dataset.kind==='mini',tag=phone?'iPhone':'Mac'
 const line=['listen','finish','work'].includes(p)?$('.say',d).textContent.replace($('.say small',d).textContent,''):['result','insert','send'].includes(p)?$(phone?'.sent':'.written span',d).textContent:phone?'Tap to speak':'⌃ ⇧ Space'
 if($('.live span').textContent!==line){$('.live b').textContent=tag;$('.live span').textContent=line}
 s.el.classList.toggle('on-phone',phone)
 }
 const stopped=s.paused||s.reduced
 if(s.stopped===stopped)return;s.stopped=stopped;s.el.classList.toggle('paused',stopped)
 $('.toggle',s.el).setAttribute('aria-label',document.body.dataset.controls.split('/')[stopped?2:0])
}
function run(now){
 raf=0
 if(!active||active.paused||active.reduced||document.hidden)return
 active.time+=previous?Math.min(.12,(now-previous)/1000):0
 previous=now;render(active);raf=requestAnimationFrame(run)
}
function wake(){cancelAnimationFrame(raf);previous=0;raf=requestAnimationFrame(run)}
function choose(){
 let best=0,next=null
 for(const s of scenes){
 const r=$(s.devices.length===2?'.duo':'.stage',s.el).getBoundingClientRect()
 const visible=Math.min(innerHeight,r.bottom)-Math.max(0,r.top)
 const score=visible/Math.min(innerHeight,r.height)
 if(score>best&&score>.1){best=score;next=s}
 }
 if(next!==active){active=next;wake()}
}
for(const s of scenes){
 render(s)
 $('.toggle',s.el).onclick=()=>{s.paused=!(s.paused||s.reduced);s.reduced=false;active=s;render(s);wake()}
 $('.again',s.el).onclick=()=>{s.time=0;s.paused=s.reduced=false;active=s;render(s);wake()}
}
motion.addEventListener('change',()=>{for(const s of scenes){s.reduced=motion.matches;s.time=0;render(s)}wake()})
document.addEventListener('visibilitychange',wake)
window.addEventListener('scroll',choose,{passive:true});window.addEventListener('resize',choose)

for(const b of all('[data-answer]'))b.onclick=()=>{
 const d=$('.phone.translate'),name={en:'English',de:'German',ja:'Japanese',es:'Spanish'}[b.dataset.lang]
 for(const q of all('[data-answer]'))q.setAttribute('aria-pressed',String(b===q))
 for(const q of [$('.answer'),$('.entered',d),$('.sent',d)]){q.textContent=b.dataset.answer;q.lang=b.dataset.lang}
 $('.target').textContent=b.textContent;$('.translate-scene h2').textContent=({zh:'说中文，回'+({en:'英文',de:'德文',es:'西班牙文',ja:'日文'})[b.dataset.lang]+'消息',en:'Reply in '+name+', speaking Chinese',de:'Auf Chinesisch sprechen, auf '+({en:'Englisch',de:'Deutsch',es:'Spanisch',ja:'Japanisch'})[b.dataset.lang]+' antworten'})[document.documentElement.lang];$('.lang',d).lastChild.textContent=' To '+name+' ﹀';$('.holding b',d).textContent=name;$('.holding strong',d).textContent='Release for '+name
 const s=scenes.find(s=>s.el.id==='translate');s.time=7.6;render(s)
}
const langKey=$('.translate .lang'),panel=$('.picker'),translation=scenes.find(s=>s.el.id==='translate')
if(langKey){
 langKey.onclick=()=>{translation.paused=true;render(translation);panel.hidden=false;$('.dismiss').focus()}
 function dismiss(){panel.hidden=true;langKey.focus()}
 $('.dismiss').onclick=dismiss
 document.addEventListener('keydown',e=>{if(e.key==='Escape'&&!panel.hidden)dismiss()})
 for(const a of all('[data-pick]'))a.onclick=()=>{dismiss();all('[data-answer]')[+a.dataset.pick].click()}
 for(const a of all('#translate .controls button,[data-answer]'))a.addEventListener('click',()=>panel.hidden=true)
}
const menu=$('.menu'),nav=$('nav')
menu.onclick=()=>{const show=nav.classList.toggle('open');menu.setAttribute('aria-expanded',String(show));if(show)$('a',nav).focus()}
function close(){nav.classList.remove('open');menu.setAttribute('aria-expanded','false')}
nav.onclick=close
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&nav.classList.contains('open')){close();menu.focus()}})
$('.theme').onclick=()=>document.documentElement.classList.toggle('dark')

const locale=$('.locale'),suggest=$('[data-suggest]'),language=navigator.language.slice(0,2)
let pref=''
try{pref=localStorage.getItem('vowrite-lang')||''}catch{}
const choice=all('[data-l]').find(a=>a.dataset.l===(pref||language))
if(choice){choice.classList.add('recommended');if(!pref)suggest.textContent=suggest.dataset.suggest+' · '+choice.textContent}
locale.ontoggle=()=>{if(locale.open)close()}
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&locale.open){locale.open=false;$('summary',locale).focus()}})
document.addEventListener('click',e=>{if(!locale.contains(e.target))locale.open=false})
for(const a of all('[data-l]'))a.onclick=()=>{
 try{localStorage.setItem('vowrite-lang',a.dataset.l)}catch{}
 const current=all('section[id]').filter(e=>e.getBoundingClientRect().top<=innerHeight*.35).pop()
 if(current){const r=current.getBoundingClientRect();a.hash=current.id+'~'+(-r.top/r.height).toFixed(5)}
}
const [anchor,ratio]=location.hash.slice(1).split('~'),el=document.getElementById(anchor)
if(el&&ratio&&Number.isFinite(+ratio))requestAnimationFrame(()=>{scrollTo(0,scrollY+el.getBoundingClientRect().top+el.offsetHeight*ratio);history.replaceState(null,'','#'+anchor)})
document.documentElement.classList.add('js')
choose()
})()
