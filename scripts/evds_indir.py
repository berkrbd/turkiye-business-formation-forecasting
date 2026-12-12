"""IE310 EVDS acquisition: run from repo root, Python 3.10+."""
import os, re, time, unicodedata, json
from pathlib import Path
from getpass import getpass
import pandas as pd
from evds import evdsAPI

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data/raw/evds"
META = ROOT / "data/metadata"
PROCESSED = ROOT / "data/processed"
for p in (RAW, META, PROCESSED):
    p.mkdir(parents=True, exist_ok=True)
START, END = "01-01-2014", "31-10-2026"
api = evdsAPI(os.environ.get("EVDS_API_KEY") or getpass("EVDS API key: "))
def norm(s):
    s = str(s).lower().replace("ı", "i")
    return "".join(c for c in unicodedata.normalize("NFKD", s) if not unicodedata.combining(c))
# Fetch relevant groups, including alternative vintages and seasonal variants.
rules = {
    "companies": r"kurulan.*kapanan|acilan.*kapanan|sirket.*istatistik",
    "real_confidence": r"reel kesim guven",
    "economic_confidence": r"ekonomik guven endeksi",
    "consumer_confidence": r"tuketici guven endeksi",
    "sector_confidence": r"(hizmet|perakende ticaret|insaat).*guven endeksi",
    "commercial_interest": r"bankalarca acilan kredilere.*faiz",
    "industrial_production": r"sanayi uretim endeksi",
    "cpi": r"tuketici fiyat endeksi",
    "capacity": r"imalat sanayi kapasite kullanim",
    "exchange_rate": r"doviz kurlari|kurlar.*doviz",
    "commercial_credit": r"ticari kredi|banka kredileri|bankacilik sektoru kredi",
    "policy_rate": r"politika faiz|merkez bankasi faiz|tcmb faiz oran",
    "unemployment": r"isgucu istatistik|is gucu durumu|isgucu durumu",
}
# Exact codes are tried independently of catalog discovery.
known = {
    "companies": ["TP.AC2.TOP.A", "TP.KAP2.TOP.A", "TP.AC2.ANO.A", "TP.AC2.LTD.A", "TP.AC2.TOP.S"],
    "real_confidence": ["TP.GY%d.N2%s" % (i, suffix) for suffix in ("", ".MA") for i in range(1,10)],
    "economic_confidence": ["TP.EKONGUV.EKGE"],
    "commercial_interest": ["TP.KTF18"],
    "capacity": ["TP.KKO", "TP.KKO.MA"],
    "exchange_rate": ["TP.DK.USD.A.YTL", "TP.DK.USD.A"],
}
# Group-level discovery; save candidate metadata for human review.
groups = api.get_sub_categories()
if groups.empty:
    groups = pd.concat([api.get_sub_categories(int(i)) for i in api.main_categories.CATEGORY_ID], ignore_index=True)
groups.to_csv(META / "evds_groups.csv", index=False, encoding="utf-8-sig")
catalog = []
errors = []
for _, row in groups.drop_duplicates("DATAGROUP_CODE").iterrows():
    name = str(row["DATAGROUP_NAME"])
    n = norm(name)
    families = [k for k, pattern in rules.items() if re.search(pattern, n)]
    if not families or "arsiv" in n and not any(k in families for k in ("cpi", "industrial_production", "unemployment")):
        continue
    try:
        series = api.get_series(row["DATAGROUP_CODE"], detail=True)
        for _, item in series.iterrows():
            label = norm(item.get("SERIE_NAME", ""))
            for family in families:
                # Restrict very broad groups to useful project candidates.
                filters = {
                    "exchange_rate": r"(usd|abd dolari|amerikan dolari).*alis",
                    "commercial_interest": r"ticari kredi",
                    "commercial_credit": r"ticari kredi",
                    "policy_rate": r"repo|politika|bir hafta",
                    "unemployment": r"issizlik orani",
                    "cpi": r"genel|tuketici fiyat endeksi",
                    "industrial_production": r"toplam sanayi|sanayi.*toplam|^sanayi uretim endeksi",
                    "capacity": r"genel|toplam|^imalat sanayi kapasite",
                }
                if family in filters and not re.search(filters[family], label):
                    continue
                catalog.append(dict(item, family=family, group=name))
        time.sleep(.15)
    except Exception as e:
        errors.append({"group": name, "error_type": type(e).__name__})
for family, codes in known.items():
    for code in codes:
        catalog.append({"SERIE_CODE": code, "family": family, "group": "explicit candidate"})
cat = pd.DataFrame(catalog).drop_duplicates("SERIE_CODE")
cat.to_csv(META / "evds_series_candidates.csv", index=False, encoding="utf-8-sig")
monthly = []
audit = []
expected = pd.period_range("2014-01", "2026-10", freq="M")
def month(value):
    v = str(value).strip()
    if re.fullmatch(r"\d{4}-\d{1,2}", v):
        return pd.Period(v, freq="M")
    return pd.to_datetime(v, dayfirst=True, errors="raise").to_period("M")

for _, item in cat.iterrows():
    code, family = item["SERIE_CODE"], item["family"]
    agg = "last" if family == "commercial_credit" else "avg" if family in ("exchange_rate", "commercial_interest", "policy_rate") else ""
    print(f"{family}: {code}", flush=True)
    try:
        df = api.get_data([code], startdate=START, enddate=END, frequency=5, aggregation_types=agg)
        if df is None or df.empty:
            raise ValueError("empty")
        df.to_csv(RAW / (code + ".csv"), index=False, encoding="utf-8-sig")
        dates = next(c for c in df.columns if norm(c) in ("tarih", "date"))
        value = next(c for c in df.columns if str(c).replace("_",".") == code)
        vals = pd.to_numeric(df[value], errors="coerce")
        idx = pd.PeriodIndex([month(x) for x in df[dates]], freq="M")
        ser = pd.Series(vals.to_numpy(), index=idx, name=code)
        if ser.index.has_duplicates:
            raise ValueError("duplicate months")
        ser = ser.reindex(expected)
        if ser.notna().sum() == 0:
            raise ValueError("no numeric observations")
        monthly.append(ser)
        audit.append({"code":code,"family":family,"aggregation":agg or "default","status":"ok","observations":int(ser.count()),"missing":int(ser.isna().sum()),"first":str(ser.first_valid_index()),"last":str(ser.last_valid_index())})
    except Exception as e:
        audit.append({"code":code,"family":family,"status":"failed","error_type":type(e).__name__})
    time.sleep(.2)
    pd.DataFrame(audit).to_csv(META / "evds_download_audit.csv", index=False)
pd.DataFrame(errors).to_csv(META / "evds_catalog_errors.csv", index=False)
if monthly:
    pd.concat(monthly, axis=1).rename_axis("month").to_csv(PROCESSED / "evds_monthly_candidates.csv", encoding="utf-8-sig")
print("Review metadata and audit before modeling; no missing values filled.")
for family in rules:
    if not any(a["family"] == family and a["status"] == "ok" for a in audit):
        print("MISSING FAMILY:", family)
