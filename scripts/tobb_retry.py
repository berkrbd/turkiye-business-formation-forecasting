"""Retry failed TOBB downloads using the existing download manifest."""
import csv
import ssl
import time
from pathlib import Path
from urllib.request import Request, urlopen
from urllib.error import HTTPError
from zipfile import ZipFile, ZIP_DEFLATED

import truststore

OUT = Path(__file__).resolve().parents[1] / "data" / "raw" / "tobb"
MANIFEST = OUT / "download_log.csv"
ARCHIVE = OUT.parent / "TOBB_raw.zip"
TLS_CONTEXT = truststore.SSLContext(ssl.PROTOCOL_TLS_CLIENT)

with MANIFEST.open(encoding="utf-8-sig", newline="") as f:
    rows = list(csv.DictReader(f))

for row in rows:
    if row["status"] == "OK" and (OUT / row["file"]).is_file():
        continue
    if row["status"] != "OK" and "HTTP Error 404" in row["error"]:
        print(f'SKIP (404): {row["file"]}')
        continue
    row["status"] = "FAILED"
    for attempt in range(1, 5):
        try:
            req = Request(row["source_url"], headers={"User-Agent": "Mozilla/5.0"})
            with urlopen(req, timeout=60, context=TLS_CONTEXT) as response:
                data = response.read()
            if not (data.startswith(b"PK\x03\x04") or
                    data.startswith(bytes.fromhex("D0CF11E0A1B11AE1"))):
                raise ValueError("Invalid Excel file signature")
            path = OUT / row["file"]
            tmp = path.with_suffix(path.suffix + ".tmp")
            tmp.write_bytes(data)
            tmp.replace(path)
            row["status"], row["error"] = "OK", ""
            print(f'OK: {row["file"]}')
            time.sleep(1)
            break
        except Exception as exc:
            row["error"] = str(exc)
            print(f'Attempt {attempt}/4: {row["file"]}: {exc}')
            if isinstance(exc, HTTPError) and exc.code == 404:
                break
            if attempt < 4:
                time.sleep(2 ** attempt)

tmp_manifest = MANIFEST.with_suffix(".tmp")
with tmp_manifest.open("w", encoding="utf-8-sig", newline="") as f:
    writer = csv.DictWriter(f, fieldnames=["file", "source_url", "status", "error"])
    writer.writeheader()
    writer.writerows(rows)
tmp_manifest.replace(MANIFEST)

files = [OUT / r["file"] for r in rows if r["status"] == "OK"]
tmp_archive = ARCHIVE.with_suffix(".zip.tmp")
with ZipFile(tmp_archive, "w", ZIP_DEFLATED) as z:
    for path in files + [MANIFEST]:
        z.write(path, path.name)
tmp_archive.replace(ARCHIVE)
print(f"{len(files)}/{len(rows)} Excel files downloaded. ZIP: {ARCHIVE}")
print("Remaining failed links:")
for row in rows:
    if row["status"] != "OK":
        print(f'{row["file"]}: {row["error"]}')
