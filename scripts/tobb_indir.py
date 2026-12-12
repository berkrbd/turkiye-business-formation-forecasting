"""TOBB resmi arşivindeki Excel dosyalarını indirir; Python 3.10+ ve truststore gerektirir."""
import csv
import ssl
import truststore
import re
import time
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urljoin, urlsplit, unquote, quote
from urllib.request import Request, urlopen
from zipfile import ZipFile, ZIP_DEFLATED

URL = 'https://www.tobb.org.tr/BilgiErisimMudurlugu/Sayfalar/KurulanKapananSirketistatistikleri.php'
OUT = Path(__file__).resolve().parents[1] / 'data' / 'raw' / 'tobb'
OUT.mkdir(parents=True, exist_ok=True)
TLS_CONTEXT = truststore.SSLContext(ssl.PROTOCOL_TLS_CLIENT)

class Links(HTMLParser):
    def __init__(self):
        super().__init__(); self.links=[]
    def handle_starttag(self, tag, attrs):
        if tag == 'a':
            href = dict(attrs).get('href')
            if href: self.links.append(href)

def fetch(url):
    req = Request(url, headers={'User-Agent':'Mozilla/5.0'})
    with urlopen(req, timeout=40, context=TLS_CONTEXT) as response:
        return response.read(), response.geturl()

def normalize(href, base):
    # Older archive links sometimes omit the slash after '..'.
    href = re.sub(r'^\.\.(?=Documents/)', '../', href.strip(), flags=re.I)
    url = urljoin(base, href)
    parts = urlsplit(url)
    return parts._replace(path=quote(unquote(parts.path), safe='/:%-._~()')).geturl()

html, base = fetch(URL)
parser = Links(); parser.feed(html.decode('utf-8', errors='replace'))
urls = list(dict.fromkeys(normalize(h, base) for h in parser.links if re.search(r'\.xlsx?(?:[?#].*)?$', h, re.I)))
print(f'{len(urls)} Excel bağlantısı bulundu.')
if not urls: raise SystemExit('Arşivde Excel bağlantısı bulunamadı; sayfa yapısı değişmiş olabilir.')
rows=[]; files=[]
for i, url in enumerate(urls, 1):
    name = re.sub(r'[<>:"/\\|?*]', '_', unquote(urlsplit(url).path.rsplit('/',1)[-1]))
    path = OUT / f'{i:03d}_{name}'
    status='OK'; error=''
    try:
        data, _ = fetch(url)
        if not (data.startswith(b'PK\x03\x04') or data.startswith(bytes.fromhex('D0CF11E0A1B11AE1'))):
            raise ValueError('Excel dosya imzası bulunamadı (HTML/hata yanıtı olabilir).')
        path.write_bytes(data); files.append(path)
    except Exception as e:
        status='FAILED'; error=str(e)
    rows.append([path.name, url, status, error])
    print(f'[{i}/{len(urls)}] {status}: {name} {error}')
    time.sleep(0.5)
manifest=OUT/'download_log.csv'
with manifest.open('w', encoding='utf-8-sig', newline='') as f:
    w=csv.writer(f); w.writerow(['file','source_url','status','error']); w.writerows(rows)
archive=OUT.parent/'TOBB_raw.zip'
with ZipFile(archive,'w',ZIP_DEFLATED) as z:
    for p in files+[manifest]: z.write(p,p.name)
print(f'{len(files)}/{len(urls)} dosya indirildi. ZIP: {archive}')
