"""Recover missing TOBB months and export the four missing EVDS indicators.

Run from the project terminal: python scripts/complete_missing_data.py
Dependencies: pandas, evds. EVDS key is requested only when local data are insufficient.
No credentials are saved; no values are imputed.
"""
import os
import re
import sys
from getpass import getpass
from pathlib import Path
from zipfile import ZipFile

import pandas as pd

# Always show progress immediately, including in the PyCharm Run window.
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(line_buffering=True)

ROOT = Path(__file__).resolve().parents[1]
TOBB = ROOT / "data/raw/tobb"
TCMB = ROOT / "data/raw/tcmb"
TOBB.mkdir(parents=True, exist_ok=True)
TCMB.mkdir(parents=True, exist_ok=True)

def valid_excel(path):
    if not path.is_file():
        return False
    with path.open("rb") as f:
        return f.read(8) == bytes.fromhex("D0CF11E0A1B11AE1")

archives = [
    ROOT / "data/raw/TOBB_raw.zip",
    ROOT / "TOBB_raw.zip",
    ROOT / "TOBB_missing_2013.zip",
    Path.home() / "Downloads/TOBB_missing_2013.zip",
    Path.home() / "Downloads/TOBB_raw.zip",
]
for m in range(6, 13):
    name = f"2013-{m:02d}.xls"
    dest = TOBB / name
    if not valid_excel(dest):
        for archive in archives:
            if not archive.is_file():
                continue
            with ZipFile(archive) as z:
                matches = [n for n in z.namelist()
                           if re.fullmatch(r"(?:\d+_)?" + re.escape(name), Path(n).name)]
                if len(matches) == 1:
                    data = z.read(matches[0])
                    if data.startswith(bytes.fromhex("D0CF11E0A1B11AE1")):
                        tmp = dest.with_suffix(".xls.part")
                        tmp.write_bytes(data)
                        tmp.replace(dest)
                        break
    print("TOBB", name, "OK" if valid_excel(dest) else "MISSING")

expected_tobb = pd.period_range("2010-01", "2026-10", freq="M")
present = set()
for path in TOBB.iterdir():
    match = re.fullmatch(r"(\d{4}-\d{2})\.xlsx?", path.name, re.I)
    if match and path.is_file():
        with path.open("rb") as f:
            sig = f.read(8)
        if sig == bytes.fromhex("D0CF11E0A1B11AE1") or sig.startswith(b"PK\x03\x04"):
            present.add(pd.Period(match[1], freq="M"))
missing_tobb = [str(m) for m in expected_tobb if m not in present]
print(f"TOBB coverage: {len(expected_tobb)-len(missing_tobb)}/{len(expected_tobb)}")
if missing_tobb:
    print("TOBB missing:", ", ".join(missing_tobb))
    print("Place TOBB_missing_2013.zip or TOBB_raw.zip in the repository root and rerun.")

# Existing project data dictionary uses 2014-01 through 2026-10.
expected = pd.period_range("2014-01", "2026-10", freq="M")
series = {
    "TP.GY1.N2": ("real_sector_confidence", "", "index"),
    "TP.GY1.N2.MA": ("real_sector_confidence_sa", "", "index"),
    "TP.KTF18": ("commercial_loan_interest", "avg", "percent"),
    "TP.DK.USD.A.YTL": ("usd_try_buying", "avg", "TRY/USD"),
    "TP.KKO2.IS.TOP": ("capacity_utilization", "", "percent"),
    "TP.KKO.MA": ("capacity_utilization_sa", "", "percent"),
}

def parse_month(value):
    value = str(value).strip()
    if re.fullmatch(r"\d{4}-\d{1,2}", value):
        return pd.Period(value, freq="M")
    return pd.to_datetime(value, dayfirst=True, errors="raise").to_period("M")

def extract(df, code):
    date = next(c for c in df.columns if str(c).strip().lower() in ("tarih", "date", "month"))
    val = next(c for c in df.columns if str(c).strip().replace("_", ".") == code)
    idx = pd.PeriodIndex([parse_month(x) for x in df[date]], freq="M")
    if idx.has_duplicates:
        raise ValueError("duplicate months")
    nums = pd.to_numeric(df[val], errors="coerce")
    return pd.Series(nums.to_numpy(), index=idx, name=code).reindex(expected)

output = TCMB / "evds_missing_monthly.csv"
local = []
print("EVDS: checking previously downloaded files...", flush=True)
for path in (ROOT / "data/processed/evds_monthly_candidates.csv", output):
    if path.exists():
        print(f"Reading local file: {path.name}", flush=True)
        local.append((path.name, pd.read_csv(path, encoding="utf-8-sig")))
api = None
api_unavailable = False


def request_key():
    key = os.environ.get("EVDS_API_KEY", "").strip()
    if key:
        print("EVDS: using API key from environment.", flush=True)
        return key
    if not sys.stdin.isatty():
        # getpass can hang in an IDE Run console without a real terminal.
        raise SystemExit(
            "EVDS needs an API key. Open PyCharm Terminal (not Run) and execute:\n"
            r"  .\.venv\Scripts\python.exe -u scripts\complete_missing_data.py"
        )
    print("EVDS API key: paste your key and press Enter (characters hidden).", flush=True)
    key = getpass("").strip()
    if not key:
        raise SystemExit("No API key entered. Existing files have not been overwritten.")
    return key


result = {}
audit = []

for code, (name, agg, unit) in series.items():
    print(f"EVDS: checking {name} ({code})...", flush=True)
    best = pd.Series(index=expected, dtype=float, name=code)
    source = "unavailable"
    candidates = list(local)
    individual = ROOT / "data/raw/evds" / (code + ".csv")
    if individual.exists():
        candidates.append((individual.name, pd.read_csv(individual, encoding="utf-8-sig")))
    for label, df in candidates:
        try:
            candidate = extract(df, code)
            if candidate.count() > best.count():
                best, source = candidate, label
        except (StopIteration, ValueError, TypeError):
            continue
    if best.count() < len(expected) and not api_unavailable:
        try:
            if api is None:
                key = request_key()
                print("EVDS: connecting to the API...", flush=True)
                from evds import evdsAPI
                api = evdsAPI(key)
                print("EVDS: API client initialized.", flush=True)
            kwargs = dict(startdate="01-01-2014", enddate="31-10-2026", frequency=5)
            if agg:
                kwargs["aggregation_types"] = agg
            print(f"EVDS: downloading {code}...", flush=True)
            fresh = extract(api.get_data([code], **kwargs), code)
            if fresh.count() >= best.count():
                best, source = fresh, "EVDS API"
        except Exception as exc:
            # Do not echo URLs or credentials contained in exception messages.
            print(code, "API error:", type(exc).__name__)
            if api is None:
                api_unavailable = True
    result[code] = best
    n = int(best.count())
    audit.append(dict(code=code, variable=name, unit=unit, aggregation=agg or "native monthly",
                      source=source, observed=n, missing=len(expected)-n,
                      first=str(best.first_valid_index()) if n else "",
                      last=str(best.last_valid_index()) if n else ""))
    print(f"{code} {name}: {n}/{len(expected)} months")

if not any(v.count() for v in result.values()):
    raise SystemExit("No EVDS observations retrieved. Existing CSV files have not been overwritten.")
pd.DataFrame(result, index=expected).rename_axis("month").to_csv(output, encoding="utf-8-sig")
pd.DataFrame(audit).to_csv(TCMB / "evds_missing_audit.csv", index=False, encoding="utf-8-sig")
print("Saved:", output)
print("No imputation performed. Verify series metadata and release dates before modeling.")
if any(row["missing"] for row in audit) or missing_tobb:
    print("Some data remain incomplete; inspect coverage above before committing.")
