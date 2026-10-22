(()=>{
const reduce=window.matchMedia('(prefers-reduced-motion: reduce)');
const videos=Array.from(document.querySelectorAll('video[data-vm]'));
if(!videos.length)return;
const labels={
 "Vowrite demo: speak, and clean text appears at your cursor":{zh:"Vowrite 演示：开口说话，干净的文字出现在光标处",de:"Vowrite-Demo: sprechen, und sauberer Text erscheint am Cursor"},
 "Vowrite overview, 80 seconds, narrated with captions":{zh:"Vowrite 概览，80 秒，带旁白与字幕",de:"Vowrite-Überblick, 80 Sekunden, mit Sprecher und Untertiteln"},
 "Vowrite walkthrough, 3 minutes, narrated with captions":{zh:"Vowrite 使用教程，3 分钟，带旁白与字幕",de:"Vowrite-Anleitung, 3 Minuten, mit Sprecher und Untertiteln"},
 "Dictation mode: your words are inserted as spoken":{zh:"口述模式：按你说的原样输入",de:"Diktiermodus: deine Worte werden wie gesprochen eingefügt"},
 "Clean mode: pauses and repeated words become a finished message":{zh:"整理模式：停顿和重复变成一条完整的消息",de:"Clean-Modus: Pausen und Wiederholungen werden zu einer fertigen Nachricht"},
 "The same thought as an email, a chat message and a note":{zh:"同一个想法，分别写成邮件、聊天消息和笔记",de:"Derselbe Gedanke als E-Mail, Chat-Nachricht und Notiz"},
 "Translate: speak Chinese and an English sentence appears at the cursor":{zh:"翻译：说中文，光标处出现英文句子",de:"Übersetzen: Chinesisch sprechen, ein englischer Satz erscheint am Cursor"},
 "Dictating on the Mac, then the Vowrite keyboard on iPhone":{zh:"先在 Mac 上口述，再看 iPhone 上的 Vowrite 键盘",de:"Diktieren auf dem Mac, dann die Vowrite-Tastatur auf dem iPhone"},
 "The Vowrite iOS app and keyboard: tap, speak, finish":{zh:"Vowrite iOS 应用与键盘：轻点、开口、完成",de:"Die Vowrite-iOS-App und -Tastatur: antippen, sprechen, fertig"},
 "From a rambling sentence to clean text":{zh:"从东拉西扯的一句话到干净的文字",de:"Vom holprigen Satz zu sauberem Text"},
 "Speak Chinese, write an English email":{zh:"说中文，写出英文邮件",de:"Chinesisch sprechen, eine englische E-Mail schreiben"},
 "One thought, three places: email, chat and note":{zh:"同一个想法，三种场合：邮件、聊天和笔记",de:"Ein Gedanke, drei Orte: E-Mail, Chat und Notiz"},
 "Settings, Models: choose a recognition provider and a cloud or local refinement provider":{zh:"设置 → 模型：选择识别服务商，以及云端或本地的润色服务商",de:"Einstellungen, Modelle: Erkennungsanbieter und Cloud- oder lokalen Bearbeitungsanbieter wählen"}
};
videos.forEach(v=>{v.dataset.vmLabel=v.getAttribute('aria-label')||''});
function pageLang(){const l=(document.documentElement.lang||'en').toLowerCase();return l.startsWith('zh')?'zh':l.startsWith('de')?'de':'en'}
function applyLanguage(){
 const lang=pageLang();
 videos.forEach(v=>{const en=v.dataset.vmLabel,text=lang==='en'?en:(labels[en]&&labels[en][lang])||en;if(text)v.setAttribute('aria-label',text)});
 const want=lang==='zh'?'zh':'en';
 const overview=document.querySelector('video[data-vm="overview"]');
 if(overview)swapVariant(overview,want);
 videos.forEach(v=>{
  if(v.dataset.vm!=='overview'&&v.dataset.vm!=='walkthrough')return;
  Array.from(v.textTracks).forEach(t=>{t.mode=t.language===want?'showing':'disabled'});
 });
}
// The overview has a Chinese-narrated cut; swap sources, poster and captions without losing the position.
function swapVariant(v,want){
 const base=want==='zh'?v.dataset.vmZh:v.dataset.vmEn;
 if(!base||v.dataset.vmVariant===want||(!v.dataset.vmVariant&&want==='en'))return;
 const dir=base.slice(0,base.lastIndexOf('/')),time=v.currentTime,resume=!v.paused;
 v.dataset.vmVariant=want;
 v.poster=dir+'/poster-1280.webp';
 Array.from(v.querySelectorAll('source,track')).forEach(n=>n.remove());
 [['webm','video/webm'],['mp4','video/mp4']].forEach(([ext,type])=>{
  const s=document.createElement('source');s.src=base+'.'+ext;s.type=type;v.appendChild(s);
 });
 [['en','English'],['zh','中文']].forEach(([code,label])=>{
  const t=document.createElement('track');
  t.kind='captions';t.label=label;t.srclang=code;t.src=base+'.'+code+'.vtt';
  if(code===want)t.default=true;
  v.appendChild(t);
 });
 v.load();
 if(time>0){
  v.addEventListener('loadedmetadata',()=>{
   v.currentTime=time;
   if(resume){const p=v.play();if(p&&p.catch)p.catch(()=>{})}
  },{once:true});
 }
}
function stillOnly(v){
 v.removeAttribute('autoplay');
 v.preload='none';
 v.setAttribute('controls','');
 try{v.pause()}catch{}
}
function applyMotion(){
 if(!reduce.matches)return;
 videos.forEach(v=>{if(v.muted&&v.loop)stillOnly(v)});
}
applyMotion();
if(reduce.addEventListener)reduce.addEventListener('change',applyMotion);
// Muted loops play only while visible, and never under reduced motion.
const loops=videos.filter(v=>v.muted&&v.loop&&v.dataset.vm==='loop');
const hero=videos.find(v=>v.dataset.vm==='hero');
const watched=hero?loops.concat(hero):loops;
if('IntersectionObserver' in window){
 const io=new IntersectionObserver(entries=>entries.forEach(e=>{
  const v=e.target;
  if(reduce.matches)return;
  if(e.isIntersecting){const p=v.play();if(p&&p.catch)p.catch(()=>{})}else v.pause();
 }),{threshold:.25});
 watched.forEach(v=>io.observe(v));
}else if(!reduce.matches){
 loops.forEach(v=>{v.setAttribute('controls','')});
}
applyLanguage();
document.addEventListener('vowrite-language-change',applyLanguage);
})();
