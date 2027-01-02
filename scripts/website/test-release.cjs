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
  for(const channel of ['-beta','']) {
    const file='docs/appcast'+channel+'.xml'
    const xml=read(file)
    const previous=xml.match(/<sparkle:shortVersionString>([^<]+)/)[1]
    const version='99.0.0.0'+(channel?'-beta.1':'')
    const home=read('docs/index.html')
    fs.writeFileSync(path.join(tmp,file),xml.replaceAll(previous,version).replace(/length="\d+"/,'length="12345678"'))
    run('node',['scripts/website/render.cjs','--check'],false)
    run('bash',['ops/scripts/release.sh','--sync-website'])
    for(const prefix of ['','de-','zh-']) {
      const download=read('docs/'+prefix+'download.html')
      assert(download.includes('v'+version+' · 12.35 MB'))
      assert(download.includes('/Vowrite-v'+version+'.dmg'))
      assert.equal(read('docs/'+prefix+'index.html').includes(version),!channel)
    }
    if(channel) assert.equal(read('docs/index.html'),home)
  }
  const template='scripts/website/render.cjs'
  fs.writeFileSync(path.join(tmp,template),read(template).replace('Speak your mind.', 'Changed headline.'))
  run('node',['scripts/website/render.cjs','--check'],false)
  console.log('Stable, beta and stale generation checks passed')
} finally {
  fs.rmSync(tmp,{recursive:true,force:true})
}
