"""Download public TOBB workbooks from the existing source manifest."""
import csv
import time
from pathlib import Path
from urllib.parse import urlsplit, urlunsplit
import requests

OUT = Path(__file__).resolve().parents[1] / "data/raw/tobb"
OUT.mkdir(parents=True, exist_ok=True)
manifest = OUT / "download_manifest.csv"
with manifest.open(encoding="utf-8-sig", newline="") as f:
    rows = list(csv.DictReader(f))
session = requests.Session()
session.headers["User-Agent"] = "Mozilla/5.0"
def valid(data, ext):
    return data.startswith(b"PK\x03\x04") if ext == ".xlsx" else data.startswith(bytes.fromhex("D0CF11E0A1B11AE1"))
report = []
for row in rows:
    month, url = row["month"], row["source_url"].strip()
    status, used, error = "missing_link", "", ""
    if url and row["filename"]:
        dest = OUT / Path(row["filename"]).name
        ext = dest.suffix.lower()
        parts = urlsplit(url)
        if parts.hostname not in ("www.tobb.org.tr", "tobb.org.tr") or ext not in (".xls", ".xlsx"):
            status = "invalid_manifest_entry"
        elif dest.exists() and valid(dest.read_bytes(), ext):
            status = "ok"
            used = "local"
        else:
            status = "failed"
            # Public data only: HTTP fallback because TOBB HTTPS fails on the user's network.
            alternatives = [urlunsplit(("http", "www.tobb.org.tr", parts.path, parts.query, "")), url]
            for candidate in dict.fromkeys(alternatives):
                for attempt in range(2):
                    try:
                        resp = session.get(candidate, timeout=35)
                        resp.raise_for_status()
                        if not valid(resp.content, ext):
                            raise ValueError("Response is not expected Excel format")
                        tmp = dest.with_suffix(ext + ".part")
                        tmp.write_bytes(resp.content)
                        tmp.replace(dest)
                        status, used, error = "ok", resp.url, ""
                        break
                    except (requests.RequestException, ValueError) as exc:
                        error = str(exc)
                        time.sleep(1)
                if status == "ok":
                    break
            time.sleep(.3)
    report.append(dict(month=month,status=status,filename=row["filename"],source_url=url,used_url=used,error=error))
    print(month, status, error, flush=True)
    with (OUT / "download_results.csv").open("w",encoding="utf-8-sig",newline="") as f:
        w = csv.DictWriter(f,fieldnames=list(report[0]))
        w.writeheader()
        w.writerows(report)
print("Verified file signatures:",sum(x["status"]=="ok" for x in report),"/",len(rows))
print("HTTP downloads are not authenticated by TLS; cross-check workbook totals against EVDS before analysis.")
