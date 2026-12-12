"""Download original TOBB monthly Excel files; run from repository root."""
import csv
import re
import time
import unicodedata
from pathlib import Path
from urllib.parse import urljoin, unquote, urlsplit
import requests
from bs4 import BeautifulSoup

PAGE = 'https://www.tobb.org.tr/BilgiErisimMudurlugu/Sayfalar/KurulanKapananSirketistatistikleri.php'
OUT = Path('data/raw/tobb')
OUT.mkdir(parents=True, exist_ok=True)
MONTHS = 'OCAK SUBAT MART NISAN MAYIS HAZIRAN TEMMUZ AGUSTOS EYLUL EKIM KASIM ARALIK'.split()
EXPECTED = {f'{y}-{m:02}' for y in range(2010, 2027) for m in range(1, 13) if (y,m) <= (2026,10)}

def norm(s):
    return ''.join(c for c in unicodedata.normalize('NFKD', s.upper().replace('ı','I')) if not unicodedata.combining(c))

s = requests.Session()
s.headers['User-Agent'] = 'Mozilla/5.0 (compatible; university research data collection)'
r = s.get(PAGE, timeout=40)
r.raise_for_status()
soup = BeautifulSoup(r.content, 'html.parser')
links = {}
for a in soup.find_all('a', href=True):
    href = urljoin(r.url, a['href'])
    path = unquote(urlsplit(href).path)
    ext = Path(path).suffix.lower()
    if ext not in ('.xls', '.xlsx'):
        continue
    label = norm(a.get_text(' ', strip=True))
    if 'SIRKET' not in label or 'ISTATISTIK' not in label:
        continue
    cell, table = a.find_parent('td'), a.find_parent('table')
    key = None
    if cell and table:
        row = table.find('tr')
        header = row.get_text(' ', strip=True) if row else ''
        years = set(re.findall(r'\b20[12]\d\b', header))
        found = [i for i,m in enumerate(MONTHS,1) if re.search(r'\b'+m+r'\b',norm(cell.get_text(' ',strip=True)))]
        if len(years)==1 and len(found)==1:
            key=f'{next(iter(years))}-{found[0]:02}'
    if not key:
        match = re.search(r'(?<!\d)(20[12]\d)[-_. ](0?[1-9]|1[0-2])(?!\d)',Path(path).stem)
        if match:
            key=f'{match[1]}-{int(match[2]):02}'
    if not key:
        print('Tarih belirlenemedi:', href)
    elif key in EXPECTED:
        links.setdefault(key, []).append((href, ext))

def valid(content, ext):
    return content.startswith(b'PK\x03\x04') if ext=='.xlsx' else content.startswith(bytes.fromhex('D0CF11E0A1B11AE1'))

report=[]
for key in sorted(EXPECTED):
    candidates=list(dict.fromkeys(links.get(key, [])))
    if len(candidates)!=1:
        report.append([key,'missing_link' if not candidates else 'ambiguous_link','',' | '.join(u for u,e in candidates)])
        print(key, 'bağlantı yok veya birden fazla'); continue
    url,ext=candidates[0]
    dest=OUT / (key+ext)
    try:
        if not (dest.exists() and valid(dest.read_bytes(),ext)):
            for attempt in range(3):
                try:
                    resp=s.get(url,timeout=45); resp.raise_for_status()
                    if not valid(resp.content,ext): raise ValueError('Excel dosyası değil')
                    dest.write_bytes(resp.content); break
                except (requests.RequestException, ValueError):
                    if attempt==2: raise
                    time.sleep(2*(attempt+1))
            time.sleep(0.6)
        report.append([key,'ok',dest.name,url]); print(key,'OK')
    except (requests.RequestException, ValueError) as exc:
        report.append([key,'failed','',url]); print(key,exc)
with (OUT/'download_manifest.csv').open('w',encoding='utf-8',newline='') as f:
    w=csv.writer(f);w.writerow(['month','status','filename','source_url']);w.writerows(report)
print('Başarılı:',sum(x[1]=='ok' for x in report),'/',len(EXPECTED))
