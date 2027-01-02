// Run with the previous docs snapshot on BEFORE_URL and this revision on WEBSITE_URL.
const { chromium } = require('playwright')
const fs = require('node:fs')
const out = process.env.WEBSITE_EVIDENCE
const { BEFORE_URL, WEBSITE_URL } = process.env
async function capture(browser) {
  for (const [label,url] of Object.entries({before:BEFORE_URL,after:WEBSITE_URL})) {
    if (!url || process.argv.includes('--card')) continue
    for (const width of [1280,390]) {
      const samples = []
      for (let n=0;n<3;n++) {
        const context = await browser.newContext({locale:'en-US',viewport:{width,height:width===390?844:900},reducedMotion:'reduce'})
        const page = await context.newPage()
        await page.goto(url)
        await page.waitForFunction(()=>performance.getEntriesByName('first-contentful-paint').length)
        samples.push(await page.evaluate(()=>({
          fcp:Math.round(performance.getEntriesByName('first-contentful-paint')[0].startTime),
          bytes:[...performance.getEntriesByType('navigation'),...performance.getEntriesByType('resource')].reduce((sum,r)=>sum+r.encodedBodySize,0)
        })))
        if (!n) await page.screenshot({path:out+'/'+label+width+'.png'})
        await context.close()
      }
      console.log(label,width,JSON.stringify(samples))
    }
  }
  const page = await browser.newPage({viewport:{width:1200,height:630},reducedMotion:'reduce',locale:'en-US'})
  await page.goto(WEBSITE_URL)
  await page.addStyleTag({content:`
    header{justify-content:center;height:90px}nav,.tools,.offer,.controls,.hero .live{display:none}
    .hero{padding-top:34px;padding-bottom:58px}.hero h1{font-size:54px}.hero .duo{width:708px;margin-top:30px}
    .brand{font-size:26px}.brand img{width:46px}
  `})
  const gap = await page.evaluate(()=>document.querySelector('.hero h1').getBoundingClientRect().top -
    document.querySelector('header').getBoundingClientRect().bottom)
  if (gap < 30 || await page.locator('.hero .live').isVisible()) throw Error('Share card spacing or caption')
  await page.screenshot({path:out+'/og-image.png'})
  if (process.argv.includes('--card')) return
  fs.writeFileSync(out+'/compare.html',`<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Vowrite · 官网对比</title>
<style>body{background:#edf1f7;font:16px system-ui;margin:16px}section{margin:auto;position:relative;max-width:1280px}img{width:100%;display:block}img+img{position:absolute;inset:0;clip-path:inset(0 0 0 var(--x,50%))}i{position:absolute;inset:0 auto 0 var(--x,50%);border-left:2px solid #185aca}input{width:100%;margin:12px 0}</style>
<section>左侧为原站，右侧为新版　<button>切换手机 / 桌面</button><input type=range aria-label="拖动对比"><div style="position:relative"><img src="before1280.png"><img src="after1280.png"><i></i></div></section>
<script>const s=document.querySelector('section');document.querySelector('input').oninput=e=>s.style.setProperty('--x',e.target.value+'%');document.querySelector('button').onclick=()=>{const w=s.style.maxWidth==='390px'?1280:390;s.style.maxWidth=w+'px';for(const img of document.images)img.src=img.src.replace(/\\d+.png$/,w+'.png')}</script>`)
}
chromium.launch().then(async browser=>{try{await capture(browser)}finally{await browser.close()}})
