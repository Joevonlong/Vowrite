const {chromium,webkit} = require('playwright')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const legacy = require('./website/legacy.json')
const base = process.env.WEBSITE_URL
const out = process.env.WEBSITE_EVIDENCE
const axe = require.resolve('axe-core/axe.min.js')
const failures = new Set()
let layouts=0, contrast=0, redirects=0, interactions=0
function fail(message) {
  if (!failures.has(message) && failures.size<12) console.error(message.slice(0,450))
  failures.add(message)
}
function watch(page) {
  page.setDefaultTimeout(4500)
  page.on('pageerror', e=>fail(page.url()+' '+e.message))
  page.on('console', e=>{if(e.type()==='error') fail(page.url()+' '+e.text())})
  page.on('response', r=>{if(r.status()>=400) fail(r.url()+' '+r.status())})
}
async function matrix(page,engine) {
  for (const prefix of ['','de-','zh-']) for (const route of ['index','help','pricing','download']) {
    const name=prefix+route+'.html'
    await page.goto(base+'/'+name)
    assert.equal(await page.locator('html').getAttribute('lang'),prefix.slice(0,2)||'en')
    await page.addScriptTag({path:axe})
    for (const theme of ['light','dark']) {
      if(theme==='dark') await page.locator('.theme').click()
      for (const width of [320,390,768,1280,1920]) {
        await page.setViewportSize({width,height:width<600?844:960})
        const issues = await page.evaluate(dark=>{
          const problems=[]
          const html=document.documentElement
          if(html.scrollWidth>innerWidth+1) problems.push('scroll '+html.scrollWidth)
          if(html.classList.contains('dark')!==dark) problems.push('theme')
          const items=[...document.querySelectorAll('header a,header button,summary,h1,h2,.copy p,.cta,.reader a,.controls button,[data-answer]')]
          for(const el of items) {
            const r=el.getBoundingClientRect()
            if(!r.width || !r.height || el.matches('details:not([open]) > div *')) continue
            if(r.left < -1 || r.right>innerWidth+1 || el.clientWidth && el.scrollWidth>el.clientWidth+2)
              problems.push('clipped '+el.outerHTML.slice(0,65))
            // A wrapped link's bounding-box center can fall between lines.
            for(const line of el.getClientRects()) {
              const x=line.left+line.width/2,y=line.top+line.height/2
              if(line.width>0 && y>0 && y<innerHeight && !el.contains(document.elementFromPoint(x,y)))
                problems.push('covered '+el.outerHTML.slice(0,65))
            }
          }
          if([...document.images].some(img=>!img.naturalWidth)) problems.push('image')
          return problems
        },theme==='dark')
        layouts++
        if(issues.length) fail([engine,name,width,theme,...issues].join(' '))
        {
          const violations=await page.evaluate(async()=>{
            const audit=await axe.run(document,{runOnly:['color-contrast']})
            return audit.violations.flatMap(v=>v.nodes.map(n=>n.target+' '+n.failureSummary))
          })
          contrast++
          for(const msg of violations) fail([engine,name,theme,msg].join(' '))
        }
      }
    }
  }
}
async function bookmarks(page) {
  for(const [route,groups] of Object.entries(legacy)) {
    if(!['index','pricing'].includes(route))
      for(const id of ['main','site-navigation','language-options']) groups['index#'+id]=id
    for(const [target,ids] of Object.entries(groups)) for(const id of ids.split(' ')) {
      for(const ext of ['','.html']) {
        const [dest,anchor]=target.split('#')
        const query='?lang=de&ref='+redirects++
        const expected=base+'/de-'+dest+'.html'+query+'#'+anchor
        const url=base+'/'+route+ext+query+(id==='-'?'':'#'+id)
        try {
          await page.goto(url,{waitUntil:'commit'})
        } catch(e) {
          if (!/interrupted|cancelled|aborted/i.test(e.message)) throw e
        }
        await page.waitForURL(expected)
        assert.equal(await page.locator('#'+anchor).count(),1,url)
      }
    }
  }
  // No query string: the original bare bookmarks must respect saved language.
  for(const saved of [null,'zh']) {
    await page.evaluate(value=>{
      localStorage.removeItem('vw4-language')
      if(value) localStorage.setItem('vowrite-lang',value)
      else localStorage.removeItem('vowrite-lang')
    },saved)
    for(const [route,groups] of Object.entries(legacy)) {
      for(const [target,ids] of Object.entries(groups)) {
        const [dest,anchor]=target.split('#')
        const id=ids.split(' ')[0]
        const expected=base+'/'+(saved?'zh-':'')+dest+'.html#'+anchor
        for(const ext of ['','.html']) {
          const url=base+'/'+route+ext+(id==='-'?'':'#'+id)
          await page.goto(url,{waitUntil:'commit'})
          const unchanged=!saved && route===dest && id===anchor
          await page.waitForURL(unchanged?url:expected)
          assert.equal(await page.locator('#'+anchor).count(),1,url)
          redirects++
        }
      }
    }
  }
  await page.goto(base+'/?lang=zh-CN#download-ios',{waitUntil:'commit'})
  await page.waitForURL(base+'/zh-download.html?lang=zh-CN#iphone')
  await page.evaluate(()=>localStorage.setItem('vowrite-lang','de'))
  await page.goto(base+'/apps#ios',{waitUntil:'commit'})
  await page.waitForURL(base+'/de-download.html#iphone')
  await page.locator('.locale summary').press('Enter')
  await page.locator('[data-l="zh"]').press('Enter')
  await page.waitForURL(/zh-download.html/)
  await page.goto(base+'/',{waitUntil:'commit'})
  await page.waitForURL(base+'/zh-index.html')
  await page.locator('.locale summary').press('Enter')
  await page.locator('[data-l="en"]').press('Enter')
  await page.waitForURL(/\/index.html/)
  interactions++
}
async function motion(page) {
  await page.setViewportSize({width:390,height:844})
  await page.goto(base+'/index.html')
  await page.locator('.menu').press('Enter')
  assert(await page.locator('nav').isVisible())
  await page.keyboard.press('Escape')
  assert(await page.locator('.menu:focus').count())
  await page.locator('.locale summary').press('Enter')
  await page.keyboard.press('Escape')
  assert(await page.locator('.locale summary:focus').count())
  assert.equal(await page.locator('[data-phase="result"]').count(),8)
  await page.locator('button.lang').press('Enter')
  await page.locator('[data-pick="2"]').press('Enter')
  assert.equal(await page.locator('.answer').getAttribute('lang'),'ja')
  for(const b of await page.locator('[data-answer]').all()) {
    await b.press('Enter')
    assert.equal(await page.locator('.answer').textContent(),await b.getAttribute('data-answer'))
  }
  // The translation picker intentionally pauses playback. Start a fresh demo.
  await page.emulateMedia({reducedMotion:'no-preference'})
  await page.goto(base+'/index.html')
  for(const id of ['top','reply','translate','mail','formal','ideas','prompt']) {
    await page.locator('#'+id+' .device').first().evaluate(e=>e.scrollIntoView({block:'center'}))
    await page.waitForFunction(id=>!!document.querySelector('#'+id+' [data-phase]:not([data-phase="result"]):not([data-phase="idle"])'),id).catch(e=>{throw Error(id+' '+e.message)})
    const changing = await page.evaluate(async()=>{
      const seen=new Set()
      const obs=new MutationObserver(records=>records.forEach(r=>{
        if(r.target.closest('.device')) seen.add(r.target.closest('.device').dataset.kind)
      }))
      obs.observe(document.body,{subtree:true,attributes:true,attributeFilter:['style','data-phase']})
      await new Promise(resolve=>setTimeout(resolve,240))
      obs.disconnect()
      return [...seen]
    })
    assert.equal(changing.length,1,id+' active devices '+changing)
  }
  await page.locator('#prompt .toggle').press('Enter')
  assert(await page.locator('#prompt.paused').count())
  await page.locator('#prompt .again').press('Enter')
  assert.equal(await page.locator('#prompt.paused').count(),0)
  await page.emulateMedia({reducedMotion:'reduce'})
  await page.waitForFunction(()=>document.querySelectorAll('[data-phase="result"]').length===8)
  interactions++
}
async function fallback(browser) {
  const page=await browser.newPage({javaScriptEnabled:false,viewport:{width:320,height:800}})
  watch(page)
  for(const prefix of ['','de-','zh-']) for(const route of ['index','pricing','help','download']) {
    await page.goto(base+'/'+prefix+route+'.html')
    assert(await page.locator('nav').isVisible())
    assert(await page.locator('h1').isVisible())
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),page.url())
    if(route==='index') assert.equal(await page.locator('.device[data-phase=result]').count(),8)
  }
  for(const route of ['apps','why','translate','demo']) {
    await page.goto(base+'/'+route)
    assert.equal(await page.locator('main a').count(),3)
  }
  await page.close()
  interactions++
}
async function run() {
  if(process.argv.includes('--live')) {
    const docs=path.resolve(__dirname,'../docs')
    for(const name of fs.readdirSync(docs,{recursive:true}).filter(n=>/\.(html|css|js|xml|png|svg|ico|txt)$/.test(n))) {
      const response=await fetch(base+'/'+name,{cache:'no-store',signal:AbortSignal.timeout(20000)})
      assert(response.ok && fs.readFileSync(path.join(docs,name)).equals(Buffer.from(await response.arrayBuffer())),name+' differs on server')
    }
  }
  for(const engine of [chromium,webkit]) {
    const browser=await engine.launch()
    try {
      const page=await browser.newPage({locale:'en-US',reducedMotion:'reduce'})
      if(process.argv.includes('--design')) {
        for(const [label,server] of Object.entries({design:process.env.WEBSITE_DESIGN_URL,product:base}))
          for(const width of [390,1280]) for(const route of ['index','help','pricing','download']) {
            await page.setViewportSize({width,height:900})
            await page.goto(server+'/'+route+'.html')
            await page.screenshot({path:path.join(out,[label,route,width,engine.name()].join('-')+'.png'),fullPage:true})
          }
        continue
      }
      watch(page)
      if(!process.argv.includes('--interactions')) await matrix(page,engine.name())
      for(const check of [motion,bookmarks,fallback]) {
        try { await check(check===fallback?browser:page) }
        catch(e) {fail(engine.name()+' '+check.name+' '+page.url()+' '+e.stack)}
      }
      console.log(engine.name(),{layouts,contrast,redirects,interactions})
    } finally {await browser.close()}
  }
  const report={layouts,contrast,redirects,interactions,failures:[...failures]}
  fs.writeFileSync(path.join(out,'results.json'),JSON.stringify(report,null,2))
  assert.equal(failures.size,0,'Website failures')
  console.log(JSON.stringify(report))
}
run().catch(e=>{console.error(e);process.exitCode=1})
