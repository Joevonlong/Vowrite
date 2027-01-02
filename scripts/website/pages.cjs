const fs = require('node:fs')
const path = require('node:path')
const docs = path.resolve(__dirname, '../../docs')
const languages = ['en','zh','de']
const pages = ['index','help','download','pricing']
const file = (lang,page) => (lang === 'en' ? '' : lang+'-')+page+'.html'
const canonical = (lang,page) => 'https://vowrite.com/'+file(lang,page).replace(/^index\.html$/, '').replace(/\.html$/, '')
const alternates = page => [...languages,'x-default'].map(lang =>
  `<link rel="alternate" hreflang="${lang}" href="${canonical(lang==='x-default'?'en':lang,page)}">`).join('')

function release(channel) {
  const xml = fs.readFileSync(path.join(docs,'appcast'+channel+'.xml'),'utf8')
  const item = xml.match(/<item>([\s\S]*?)<\/item>/)[1].replace(/<!\[CDATA\[[\s\S]*?\]\]>/g,'')
  const version = item.match(/<sparkle:shortVersionString>(\d+(?:\.\d+){3}(?:-beta\.\d+)?)<\//)[1]
  const enclosure = item.match(/<enclosure\s[^>]+>/)[0]
  const url = enclosure.match(/\burl="([^"]+)"/)[1]
  const bytes = Number(enclosure.match(/\blength="(\d+)"/)[1])
  if (version.includes('-beta.') !== Boolean(channel) || !bytes ||
      url !== `https://github.com/Joevonlong/Vowrite/releases/download/v${version}/Vowrite-v${version}.dmg`)
    throw Error('Invalid release enclosure for '+version)
  return {version,url,label:`v${version} · ${(bytes/1e6).toFixed(2)} MB`}
}
const stable = release(''), beta = release('-beta')
// Stable wins when both feeds describe the same four-part release.
const stableParts = stable.version.split('.').map(Number)
const betaParts = beta.version.split('-')[0].split('.').map(Number)
const firstDifference = betaParts.findIndex((part,i)=>part !== stableParts[i])
const primary = firstDifference >= 0 && betaParts[firstDifference] > stableParts[firstDifference] ? beta : stable

function meta(lang,page,title,description) {
  const url = canonical(lang,page)
  const image = 'https://vowrite.com/og-image.png'
  const schema = {'@context':'https://schema.org','@type':'SoftwareApplication',name:'Vowrite',
    operatingSystem:'macOS 14+',applicationCategory:'ProductivityApplication',softwareVersion:primary.version,
    downloadUrl:primary.url,offers:{'@type':'Offer',price:0,priceCurrency:'USD'}}
  return `<title>Vowrite · ${title}</title><meta name="description" content="${description}">
<link rel="canonical" href="${url}">${alternates(page)}
<meta property="og:type" content="website"><meta property="og:url" content="${url}">
<meta property="og:title" content="Vowrite · ${title}"><meta property="og:description" content="${description}">
<meta property="og:image" content="${image}"><meta name="twitter:card" content="summary_large_image">
<meta name="twitter:image" content="${image}"><link rel="apple-touch-icon" href="apple-touch-icon.png">
${page==='index'?'<script type="application/ld+json">'+JSON.stringify(schema)+'</script>':''}
<script src="routes.js"></script>`
}
function generate(render) {
  const emit = (name,data) => {
    const dest = path.join(docs,name)
    if (process.argv.includes('--check')) {
      if (fs.readFileSync(dest,'utf8') !== data+'\n') throw Error('Regenerate '+name+' with node scripts/website/render.cjs')
    } else fs.writeFileSync(dest,data+'\n')
  }
  const locations = []
  for (const lang of languages) for (const page of pages) {
    emit(file(lang,page),render(lang,page))
    locations.push('<url><loc>'+canonical(lang,page)+'</loc></url>')
  }
  emit('sitemap.xml','<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'+locations.join('\n')+'\n</urlset>')
  for (const [route,[page,id]] of Object.entries({why:['index','reply'],apps:['download','mac'],translate:['help','translate'],demo:['index','top']})) {
    const links = languages.map((lang,i)=>`<a lang="${lang}" href="${file(lang,page)}#${id}">${['English','中文','Deutsch'][i]}</a>`)
    emit(route+'.html',`<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Vowrite</title><link rel="icon" href="favicon.svg"><meta property="og:image" content="https://vowrite.com/og-image.png"><link rel="canonical" href="${canonical('en',page)}"><script src="routes.js"></script><body><main>Vowrite · ${links.join(' · ')}</main></body></html>`)
  }
}
module.exports = {generate,meta,stable,beta,primary}
