#!/usr/bin/env python3
"""Verify generated pages, approved product facts and local references offline."""
from pathlib import Path
from html.parser import HTMLParser
from urllib.parse import urlsplit
from xml.etree import ElementTree as ET
import hashlib, json, plistlib, re, subprocess, sys

root = Path(__file__).resolve().parents[1]
docs = root / 'docs'
kit = root / 'VowriteKit/Sources/VowriteKit'
source = root / 'scripts/website'
subprocess.run(['node', source/'render.cjs', '--check'], check=True)
subprocess.run(['node', source/'check-routes.cjs'], check=True, stdout=subprocess.DEVNULL if '--json' in sys.argv else None)

def require(condition, message):
    if not condition:
        raise SystemExit(message)

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.ids, self.refs, self.head, self.text = set(), [], [], []
        self.raw = path.read_text()
        self.feed(self.raw)

    def handle_starttag(self, tag, attrs):
        data = dict(attrs)
        if 'id' in data:
            require(data['id'] not in self.ids, 'Duplicate ID '+data['id'])
            self.ids.add(data['id'])
        if tag in ('link','meta','html','h1'):
            self.head.append((tag,data))
        for key in ('href','src'):
            if key in data:
                self.refs.append(data[key])

    def handle_data(self, data):
        self.text.append(data)

pages = {p.name: Page(p) for p in docs.glob('*.html')}
for name, page in pages.items():
    for ref in page.refs:
        url = urlsplit(ref)
        if url.scheme:
            require(url.scheme == 'https' and url.netloc, 'Unexpected URL '+ref)
            if url.netloc != 'vowrite.com':
                continue
        target = url.path.lstrip('/') or ('index.html' if url.netloc else name)
        if '.' not in target:
            target += '.html'
        require((docs/target).is_file(), name+' broken link '+ref)
        if url.fragment:
            require(url.fragment in pages[target].ids, name+' missing anchor '+ref)

baseline = json.loads((source/'facts.json').read_text())
registry = kit/'Resources/providers.json'
config = kit/'Config/LanguageConfig.swift'
codes = re.findall(r'^\s*case \w+ = "([a-zA-Z-]+)"',config.read_text().split('enum SupportedLanguage:',1)[1].split('}',1)[0],re.M)
roots = list(dict.fromkeys(code.split('-')[0] for code in codes if code != 'auto'))
require(roots == baseline['languages'], 'Review target language families and translations')
providers = json.loads(registry.read_text())['providers']
def catalog(capability):
    names, ids = [], set()
    for entry in providers:
        if entry['id'] in ('ollama','mlxServer','custom','sherpa') or not entry['capabilities'][capability]:
            continue
        name = entry['name'].split(' (')[0]
        if name not in names:
            names.append(name)
        ids.update(m['id'].split('/')[-1] for m in entry[capability]['models'] if m.get('isVisible',True))
    return names, sorted(ids)

speech, stt = catalog('stt')
writing, polish = catalog('polish')
require(stt == baseline['stt'] and polish == baseline['polish'], 'Review visible cloud model IDs')
require(digest(registry) == baseline['registry'] and digest(config) == baseline['config'],
        'Product source changed. Audit scripts/website/facts.json and all three languages.')
# The legacy beta feed contains a literal --beta within an XML comment.
stable, beta = [ET.fromstring(re.sub(r'<!--.*?-->', '', (docs/f).read_text(), flags=re.S)).find('channel/item/enclosure').attrib for f in ('appcast.xml','appcast-beta.xml')]
def release_version(item):
    return item['url'].split('/')[-2][1:]

def parts(item):
    return tuple(map(int, release_version(item).split('-')[0].split('.')))

primary = beta if parts(beta) > parts(stable) else stable
version = re.search(r'static let current = "([^"]+)"',(kit/'Version.swift').read_text())[1]
plist = plistlib.loads((root/'VowriteMac/Resources/Info.plist').read_bytes())
require(plist['CFBundleShortVersionString']==version.split('-')[0], 'Mac plist/version mismatch')
canonical = set()
for lang in ('en','zh','de'):
    prefix = '' if lang=='en' else lang+'-'
    for route in ('index','pricing','download','help'):
        name = prefix+route+'.html'
        page = pages[name]
        url = 'https://vowrite.com/'+('' if name=='index.html' else name[:-5])
        canonical.add(url)
        require(('link',dict(rel='canonical',href=url)) in page.head and
                sum(tag=='h1' for tag,_ in page.head)==1 and
                {a['hreflang'] for t,a in page.head if 'hreflang' in a}=={'en','de','zh','x-default'}, name+' metadata')
        require('og-image.png' in page.raw and 'name="description"' in page.raw, name+' sharing')
    home = pages[prefix+'index.html']
    require('iOS' in home.raw and not re.search('预览|上架|preview|Vorschau|App Store|Xcode',home.raw,re.I), prefix+'home status')
    require(baseline['labels'][lang] in home.text, lang+' target language names')
    for names in (speech,writing):
        require(' · '.join(names) in home.text, lang+' provider list')
    section = home.raw.split('id="models"',1)[1].split('</section>',1)[0]
    totals = [len(set(speech+writing)),len(speech),len(stt),len(writing),len(polish),len(stt)+len(polish)]
    require(list(map(int,re.findall(r'\d+',re.sub('<[^>]*>',' ',section))))==totals, lang+' catalog counts')
    require(list(map(int,re.findall('<b>([0-9]+)</b>',home.raw.split('class="numbers"',1)[1].split('</section>',1)[0]))) ==
            [len(roots),len(writing),len(polish)], lang+' translation counts')
    require(re.search(r'\b'+str(len(roots))+r'\b',home.raw.split('id="faq"',1)[1]),lang+' FAQ count')
    download = pages[prefix+'download.html']
    for item in (stable,beta):
        require(item['url'] in download.refs and f"{int(item['length'])/1e6:.2f} MB" in download.raw, lang+' DMG')
    require(re.findall(r'<a class="cta" href="([^"]+)"', download.raw) == [primary['url']],
            lang+' primary download')
    schema = json.loads(re.search(r'<script type="application/ld\+json">(.*?)</script>', home.raw)[1])
    require(schema['downloadUrl'] == primary['url'] and schema['softwareVersion'] == release_version(primary),
            lang+' structured release')
    for page in (download,pages[prefix+'help.html']):
        require('Xcode' in page.raw and baseline['status'][lang] in page.raw, lang+' iPhone availability')
require({entry[0].text for entry in ET.parse(docs/'sitemap.xml').getroot()}==canonical, 'Sitemap mismatch')
for name, sha in baseline['protected'].items():
    require((docs/name).is_file() and digest(docs/name)==sha, name+' missing or changed')
report = dict(pages=len(canonical), languages=len(roots), counts=totals, links=sum(len(p.refs) for p in pages.values()))
print(('' if '--json' in sys.argv else 'Website checks: ')+json.dumps(report))
