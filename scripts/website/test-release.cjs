// Exercise both channels in an isolated copy. No product files or feeds are modified.
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const {spawnSync} = require('node:child_process')
const assert = require('node:assert/strict')
const root = path.resolve(__dirname,'../..')
const tmp = fs.mkdtempSync(path.join(os.tmpdir(),'vowrite-site-'))
const read = file=>fs.readFileSync(path.join(tmp,file),'utf8')
function run(cmd,args,success=true) {
  const result=spawnSync(cmd,args,{cwd:tmp,encoding:'utf8'})
  assert.equal(result.status===0,success,result.stderr||result.stdout)
}
try {
  for(const name of ['docs','scripts/website','scripts/check-website.py','ops/scripts/website-check.sh',
    'ops/scripts/release.sh','VowriteMac/Resources/Info.plist','VowriteKit/Sources/VowriteKit/Config/LanguageConfig.swift',
    'VowriteKit/Sources/VowriteKit/Version.swift','VowriteKit/Sources/VowriteKit/Resources/providers.json']) {
    fs.cpSync(path.join(root,name),path.join(tmp,name),{recursive:true})
  }
  for(const [channel,version] of [['-beta','99.10.0.0-beta.1'],['','99.9.0.0'],['','99.10.0.0'],['','99.10.0.1']]) {
    const file='docs/appcast'+channel+'.xml'
    const xml=read(file)
    const previous=xml.match(/<sparkle:shortVersionString>([^<]+)/)[1]
    const expected=version==='99.9.0.0'?'99.10.0.0-beta.1':version
    fs.writeFileSync(path.join(tmp,file),xml.replaceAll(previous,version).replace(/length="\d+"/,'length="12345678"'))
    run('node',['scripts/website/render.cjs','--check'],false)
    run('bash',['ops/scripts/release.sh','--sync-website'])
    for(const prefix of ['','de-','zh-']) {
      const download=read('docs/'+prefix+'download.html')
      assert(download.includes('v'+version+' · 12.35 MB'))
      assert(download.includes('/Vowrite-v'+version+'.dmg'))
      const url=download.match(/<a class="cta" href="([^"]+)"/)[1]
      assert(url.endsWith('/Vowrite-v'+expected+'.dmg'))
      const home=read('docs/'+prefix+'index.html')
      assert(home.includes('"softwareVersion":"'+expected+'"'))
      assert(home.includes('"downloadUrl":"'+url+'"'))
      if (!channel) assert(!/notarized|公证|notarisiert/.test(download))
    }
  }
  const template='scripts/website/render.cjs'
  fs.writeFileSync(path.join(tmp,template),read(template).replace('Speak your mind.', 'Changed headline.'))
  run('node',['scripts/website/render.cjs','--check'],false)
  console.log('Stable, beta and stale generation checks passed')
} finally {
  fs.rmSync(tmp,{recursive:true,force:true})
}
