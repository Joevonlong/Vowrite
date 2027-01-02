// Historic bookmarks. Keep deep links working on static hosts without rewrite rules.
function resolveBookmark() {
  const match = location.pathname.split('/').pop().match(/^(?:(zh|de)-)?(index|pricing|download|help|why|apps|translate|demo)?(?:\.html)?$/)
  if (!match) return
  const [, prefix, page = 'index'] = match
  const params = new URLSearchParams(location.search)
  const requested = (params.get('lang') || params.get('language') || '').toLowerCase().split(/[-_]/)[0]
  let saved
  try { saved = localStorage.getItem('vowrite-lang') || localStorage.getItem('vw4-language') } catch {}
  const supported = value => ['en','zh','de'].includes(value)
  const lang = supported(requested) ? requested : prefix || (supported(saved) ? saved : 'en')
  let id = location.hash.slice(1)
  try { id = decodeURIComponent(id) } catch {}
  const common = ['main','site-navigation','language-options']
  const defaults = {why:'index#reply', apps:'download#mac', translate:'help#translate', demo:'index#top'}
  let target = defaults[page]
  if (target && common.includes(id)) target = 'index#'+id
  else if (page === 'apps' && id === 'ios') target = 'download#iphone'
  else if (page === 'demo' && id === 'configuration') target = 'help#setup'
  else if (page === 'index') {
    const groups = {
      'index#top':'hero-loop live-demo overview overview-title walkthrough walkthrough-title short-clips clips-title result',
      'index#reply':'features dictation feature-details cleanup vc-clean compare',
      'index#mail':'expression vc-style',
      'index#translate':'translation vc-translate',
      'help#translate':'translation-triggers translation-details translation-flow',
      'download#mac':'platforms platform-mac mac-details download download-mac',
      'download#iphone':'platform-ios ios-details download-ios',
      'index#models':'configuration vc-settings providers provider-details',
      'index#start':'how-it-works',
      'index#main':'about'
    }
    target = /^trDemo/.test(id) ? 'index#translate' :
      Object.keys(groups).find(key => groups[key].split(' ').includes(id))
  } else if (page === 'pricing') {
    if (/^(provider-reference|usage-official-title)$/.test(id)) target = 'pricing#rates'
    else if (/^usage-(providers|provider-title|flow-speech|writing.*|combination-.*|demo-note|live)$/.test(id)) target = 'pricing#free'
    else if (/^usage-/.test(id)) target = 'pricing#main'
  }
  if (target || lang !== (prefix || 'en')) {
    const [dest, anchor] = target ? target.split('#') : [page,location.hash.slice(1)]
    location.replace((lang === 'en' ? '' : lang+'-')+dest+'.html'+location.search+(anchor ? '#'+anchor : ''))
  }
}
resolveBookmark()
window.addEventListener('hashchange', resolveBookmark)
