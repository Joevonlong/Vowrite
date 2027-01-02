// Exercise the shipped script against the independent bookmark inventory.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const legacy = require('./legacy.json')
const read = file => fs.readFileSync(path.join(__dirname,'../../docs',file),'utf8')
const script = new vm.Script(read('routes.js'), {filename:'routes.js'})
const origin = 'https://vowrite.com'
const anchors = new Map()
for (const prefix of ['', 'zh-', 'de-']) {
  for (const page of ['index','help','pricing','download']) {
    const file = prefix+page+'.html'
    anchors.set(file,new Set([...read(file).matchAll(/\sid="([^"]+)"/g)].map(m=>m[1])))
  }
}

let checked = 0
function redirect(url,saved) {
  const {pathname,search,hash} = new URL(url,origin)
  let next
  script.runInNewContext({
    location:{pathname,search,hash,replace(to) {next = new URL(to,origin+url)}},
    localStorage:{getItem:key=>key==='vowrite-lang'?saved:null},
    window:{addEventListener() {}},URLSearchParams
  },{timeout:500})
  return next
}
function verify(url,expected,saved) {
  const next = redirect(url,saved)
  assert.equal(next?.href ?? origin+url,origin+expected,url+' saved='+saved)
  if (next) assert.equal(redirect(expected,saved),undefined,'Repeated redirect at '+expected)
  checked++
}
for (const [route,groups] of Object.entries(legacy)) {
  for (const [target,ids] of Object.entries(groups)) for (const id of ids.split(' ')) {
    const [page,anchor] = target.split('#')
    for (const [query,saved,prefix] of [['',null,''],['','zh','zh-'],['?lang=de&ref=test','zh','de-']]) {
      const file = prefix+page+'.html'
      assert(anchors.get(file)?.has(anchor),file+' missing #'+anchor)
      for (const entry of [route,route+'.html',...(route==='index'?['']:[])]) {
        const url = '/'+entry+query+(id==='-'?'':'#'+id)
        const unchanged = route===page && id===anchor && !prefix
        verify(url,unchanged?url:'/'+file+query+'#'+anchor,saved)
      }
    }
  }
}
for (const [file,ids] of anchors) for (const id of ['',...ids]) {
  const url = '/'+file+(id?'#'+id:'')
  assert.equal(redirect(url,null),undefined,'Unexpected redirect at '+url)
  checked++
}
console.log('Route checks:',checked)
