"""IE310: build monthly data from official TOBB/TUIK/TCMB files.

Run from PyCharm with pandas, xlrd and openpyxl installed.
No API key, network requests, model fitting, interpolation or complete-case deletion.
All 202 target months are retained; unavailable indicators remain blank (R reads as NA).
"""
import re
import unicodedata
from pathlib import Path
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data/raw"
OUT = ROOT / "data/processed"
OUT.mkdir(parents=True, exist_ok=True)
MONTHS = pd.period_range("2010-01", "2026-10", freq="M")
audit = []
dictionary = []

def norm(x):
    x = str(x).lower().replace("ı", "i")
    x = "".join(c for c in unicodedata.normalize("NFKD", x) if not unicodedata.combining(c))
    return " ".join(x.split())

def count(x, blank_zero=False):
    if pd.isna(x):
        if blank_zero:
            return 0
        raise ValueError("Missing count")
    if isinstance(x, str):
        x = x.strip()
        if re.fullmatch(r"\d{1,3}(?:\.\d{3})+", x):
            x = x.replace(".", "")
    v = float(x)
    if v < 0 or not v.is_integer():
        raise ValueError(f"Invalid count: {x}")
    return int(v)

def month_of_file(name):
    stem = re.sub(r"^\d+_", "", Path(name).stem)
    if re.fullmatch(r"\d{4}-\d{2}", stem):
        return pd.Period(stem, freq="M")
    m = re.fullmatch(r"istatistik_(\d+)_(\d{4})", stem)
    if m:
        return pd.Period(f"{m[2]}-{int(m[1]):02d}", freq="M")
    names = "ocak subat mart nisan mayis haziran temmuz agustos eylul ekim kasim aralik".split()
    year = re.search(r"20\d{2}", stem)
    if year:
        for i, name in enumerate(names, 1):
            if name in norm(stem):
                return pd.Period(f"{year[0]}-{i:02d}", freq="M")
    return None

def one_sheet(xls, pattern):
    matches = [s for s in xls.sheet_names if re.fullmatch(pattern, norm(s))]
    if len(matches) != 1:
        raise ValueError(f"Expected one sheet matching {pattern}, got {matches}")
    return matches[0], xls.parse(matches[0], header=None, dtype=object)

def tobb_province(df):
    headers = []
    for i, row in df.iterrows():
        labels = {}
        for c, value in row.items():
            label = norm(value).rstrip("*").strip()
            if label in ("kurulan", "acilan", "tasfiye", "kapanan"):
                labels.setdefault(label, c)
        if ("kurulan" in labels or "acilan" in labels) and "tasfiye" in labels and "kapanan" in labels:
            headers.append((i, [labels.get("kurulan", labels.get("acilan")), labels["tasfiye"], labels["kapanan"]]))
    if len(headers) != 1:
        raise ValueError(f"Ambiguous monthly headings: {headers}")
    i, cols = headers[0]
    for c in cols:
        if norm(df.iat[i+1, c]) != "sirket" or not norm(df.iat[i+1, c+1]).startswith("koop"):
            raise ValueError("Unexpected company/cooperative subheading")
    totals = [row for j, row in df.iterrows() if j > i and
              any(norm(v) in ("toplam", "genel toplam", "turkiye toplami") for v in row.iloc[:cols[0]])]
    if len(totals) != 1:
        raise ValueError(f"Expected one national total; found {len(totals)}")
    return [count(totals[0].iloc[c]) for col in cols for c in (col, col+1)]

def tobb_overview(df):
    headers = [(i,c) for i,row in df.iterrows() for c,v in row.items() if norm(v) == "kooperatif"]
    if len(headers) != 1:
        raise ValueError("Ambiguous overview cooperative column")
    _, c = headers[0]
    vals = []
    for label in ("kurulan", "kapanan"):
        rows = [row for _,row in df.iterrows()
                if label in [norm(v) for v in row.iloc[:c-2]]
                and "sayi" in [norm(v) for v in row.iloc[:c-2]]]
        if len(rows) != 1:
            raise ValueError(f"Ambiguous overview row: {label}")
        total = count(rows[0].iloc[c+1])
        coop = count(rows[0].iloc[c], blank_zero=True)
        vals += [total-coop, coop]
    return vals

def tobb_data():
    files = {}
    for p in sorted((RAW/"tobb").glob("*.xls*")):
        m = month_of_file(p.name)
        if m is None or m not in MONTHS:
            continue
        # Prefer the canonical YYYY-MM filename if a raw archive copy also exists.
        if m not in files or p.stem == str(m):
            files[m] = p
    missing = [str(m) for m in MONTHS if m not in files]
    if missing:
        raise RuntimeError(f"Missing TOBB workbooks: {missing}. Run complete_missing_data.py first.")
    rows = []
    for m in MONTHS:
        p = files[m]
        with pd.ExcelFile(p) as xls:
            sheet, province = one_sheet(xls, r"iller(?:_\d+)?")
            _, overview = one_sheet(xls, r"genel gorunum(?:_\d+)?")
            values = tobb_province(province)
            g = tobb_overview(overview)
        status = "ok" if g == values[:2]+values[4:] else "mismatch"
        if status != "ok":
            print(f"TOBB WARNING {m}: provincial total {values} vs overview {g}; retaining province table")
        rows.append([m, *values, status, p.name, sheet, *g])
    cols = ["month","companies_founded","cooperatives_founded","companies_liquidated",
            "cooperatives_liquidated","companies_closed","cooperatives_closed",
            "crosscheck_status","source_file","source_sheet","overview_companies_founded",
            "overview_cooperatives_founded","overview_companies_closed","overview_cooperatives_closed"]
    frame = pd.DataFrame(rows, columns=cols).set_index("month")
    frame.to_csv(OUT/"tobb_monthly.csv", encoding="utf-8-sig")
    print(f"TOBB: {len(frame)}/{len(MONTHS)} months; {sum(frame.crosscheck_status!='ok')} cross-check differences")
    for col in cols[1:7]:
        dictionary.append([col,"TOBB","count","National monthly province table (ILLER); companies exclude cooperatives"])
    return frame[cols[1:7]]

def dates_to_month(values):
    text = values.astype(str).str.strip()
    return pd.PeriodIndex(pd.to_datetime(text, format="%Y-%m", errors="raise"), freq="M")

def check_series(series, name, source, unit, rule):
    series = series.rename(name)
    if series.index.has_duplicates:
        raise ValueError(f"{name}: duplicate monthly rows after filtering; inspect source")
    series = series.sort_index()
    dictionary.append([name, source, unit, rule])
    return series

def tuik_read(filename):
    df = pd.read_csv(RAW/"tuik"/filename, sep=";", encoding="utf-8-sig", dtype=str)
    df.columns = [norm(re.sub(r"\s*\([^)]*\)\s*$", "", c)) for c in df.columns]
    if df.columns.has_duplicates:
        raise ValueError(f"{filename}: ambiguous column names")
    return df

def select(df, criteria):
    result = df
    for col, expected in criteria.items():
        if col not in result:
            raise ValueError(f"Missing field {col}; actual fields: {list(df.columns)}")
        exp = [expected] if isinstance(expected, str) else expected
        result = result[result[col].map(norm).isin([norm(v) for v in exp])]
    return result

def tuik_series(df, name, filename, filters, unit="index"):
    base = {"cografi kapsam":"Türkiye","gozlem sikligi":"Aylık"}
    chosen = select(df, {**base, **filters})
    if chosen.empty:
        raise ValueError(f"{name}: no rows matching {filters}")
    # Do not mix revision vintages. Select the newest vintage only when multiple are present.
    if "revizyon donemi" in chosen and chosen["revizyon donemi"].nunique() > 1:
        raise ValueError(f"{name}: multiple revision vintages; explicitly choose one")
    idx = dates_to_month(chosen["zaman"])
    val = pd.to_numeric(chosen["gozlem degeri"].str.replace(",",".",regex=False), errors="coerce")
    frame = pd.DataFrame({"month":idx, "value":val.to_numpy()})
    # Only collapse identical duplicate observations; conflicting duplicates are an error.
    if (frame.groupby("month").value.nunique(dropna=False)>1).any():
        raise ValueError(f"{name}: conflicting values for same month after filtering")
    series = frame.drop_duplicates("month").set_index("month").value
    return check_series(series, name, "TUIK/"+filename, unit, str(filters))

def tuik_data():
    out = []
    economic = tuik_read("economic_confidence.csv")
    out.append(tuik_series(economic,"economic_confidence","economic_confidence.csv",
         {"istatistiksel gosterge":"Ekonomik Güven Endeksi","mevsimsel duzeltme":"Arındırılmamış","endeks-degisim":"Endeks"}))
    consumer = tuik_read("consumer_confidence.csv")
    out.append(tuik_series(consumer,"consumer_confidence","consumer_confidence.csv",
         {"guven gostergesi":"Tüketici güven endeksi","mevsimsel duzeltme":"Arındırılmamış","endeks-degisim":"Endeks"}))
    cpi = tuik_read("cpi.csv")
    cp = tuik_series(cpi,"cpi","cpi.csv",{"siniflama duzeyi":"TÜFE","endeks-degisim":"Endeks",
                     "temel donem/yil":"2025"}, "index 2025=100")
    out.append(cp)
    # Calculate on the full history, before restricting to TOBB dates.
    cp = cp.reindex(pd.period_range(cp.index.min(),cp.index.max(),freq="M"))
    out.append(check_series(100*(cp/cp.shift(1)-1),"inflation_mom","Derived from TUIK CPI","percent","100*(CPI/CPI_lag1-1)"))
    out.append(check_series(100*(cp/cp.shift(12)-1),"inflation_yoy","Derived from TUIK CPI","percent","100*(CPI/CPI_lag12-1)"))
    industry = tuik_read("industrial_production.csv")
    out.append(tuik_series(industry,"industrial_production","industrial_production.csv",
         {"iktisadi faaliyet (nace rev2)":"Toplam Sanayi","istatistiksel gosterge":"Sanayi Üretim Endeksi",
          "mevsimsel duzeltme":"Arındırılmamış","temel donem/yil":"2021","endeks-degisim":"Endeks","faaliyet grubu":"Toplam"},"index 2021=100"))
    sectors = tuik_read("sectoral_confidence.csv")
    for key,label in [("services","Hizmet sektörü güven endeksi"),("retail","Perakende ticaret sektörü güven endeksi"),("construction","İnşaat sektörü güven endeksi")]:
        # Check both documented wording variants of the retail label.
        labels = [label, "Perakende ticaret güven endeksi"] if key=="retail" else [label]
        out.append(tuik_series(sectors,key+"_confidence","sectoral_confidence.csv",
          {"guven gostergesi":labels,"mevsimsel duzeltme":"Arındırılmamış","endeks-degisim":"Endeks"}))
    unemployment = tuik_read("unemployment.csv")
    available = [v for v in unemployment["isgucu gostergeleri"].dropna().unique() if norm(v).startswith("issizlik orani")]
    if not available:
        raise ValueError("Unemployment rate label not found")
    out.append(tuik_series(unemployment,"unemployment_rate_sa","unemployment.csv",
         {"istatistiksel gosterge":"Temel İşgücü Göstergeleri","isgucu gostergeleri":available,"temel yas":"15+",
          "mevsimsel duzeltme":"Mevsim etkilerinden arındırılmış","cinsiyet":"Toplam"},"percent"))
    return pd.concat(out,axis=1).reindex(MONTHS)

def tcmb_data():
    path = RAW/"tcmb"/"evds_missing_monthly.csv"
    if not path.exists():
        raise RuntimeError("Missing evds_missing_monthly.csv. Run complete_missing_data.py first.")
    df = pd.read_csv(path, encoding="utf-8-sig")
    idx = dates_to_month(df["month"])
    mapping = {
        "TP.GY1.N2":("real_sector_confidence","index","Native monthly"),
        "TP.GY1.N2.MA":("real_sector_confidence_sa","index","Seasonally adjusted"),
        "TP.KTF18":("commercial_loan_interest","percent","Weekly to monthly average; confirm EVDS metadata"),
        "TP.DK.USD.A.YTL":("usd_try_buying","TRY/USD","Daily to monthly average"),
        "TP.KKO2.IS.TOP":("capacity_utilization","percent","Native monthly"),
        "TP.KKO.MA":("capacity_utilization_sa","percent","Seasonally adjusted"),
    }
    out = []
    for code,(name,unit,rule) in mapping.items():
        v = pd.to_numeric(df[code],errors="coerce")
        out.append(check_series(pd.Series(v.to_numpy(),index=idx),name,"TCMB EVDS "+code,unit,rule))
    # Policy rates are effective-dated changes, not equally spaced observations.
    # Expand only from the first known effective date; monthly average is day weighted.
    p = pd.read_csv(RAW/"tcmb"/"policy_rate.csv",encoding="utf-8-sig")
    d = pd.to_datetime(p["Tarih"],format="%d.%m.%Y")
    rate = pd.Series(pd.to_numeric(p["Borç Verme"],errors="raise").to_numpy(),index=d).sort_index()
    if rate.index.has_duplicates:
        raise ValueError("Duplicate policy rate effective dates")
    days = pd.date_range(rate.index.min(),MONTHS[-1].end_time.normalize(),freq="D")
    daily = rate.reindex(days).ffill()
    avg = daily.groupby(daily.index.to_period("M")).mean()
    # First month is partial; do not treat it as a full-month average.
    if rate.index.min().day != 1:
        avg = avg.drop(rate.index.min().to_period("M"))
    out.append(check_series(avg,"policy_rate","TCMB policy_rate.csv","percent",
                            "Day-weighted monthly mean of effective rate; first partial month excluded; verify series definition"))
    # Credit stocks: latest reported observation within each month, not a flow sum.
    credit = pd.read_excel(RAW/"tcmb"/"commercial_credit_volume_2024_2026.xlsx",engine="openpyxl")
    dates = pd.to_datetime(credit["Tarih"],format="%d-%m-%Y",errors="coerce")
    c = pd.DataFrame({"date":dates,"credit":pd.to_numeric(credit["TP_HPBITABLO6_20"],errors="coerce")}).dropna()
    c = c.sort_values("date")
    monthly = c.groupby(c.date.dt.to_period("M")).credit.last()
    out.append(check_series(monthly,"commercial_credit_volume","TCMB EVDS TP.HPBITABLO6.20","source unit (verify metadata)",
                            "Last available weekly stock in month; short coverage retained, no imputation"))
    return pd.concat(out,axis=1).reindex(MONTHS)

def main():
    t = tobb_data()
    u = tuik_data()
    c = tcmb_data()
    master = pd.concat([t,u,c],axis=1).reindex(MONTHS)
    if len(master)!=202 or master.index.has_duplicates or master.companies_founded.isna().any():
        raise ValueError("Invalid master target coverage")
    if master.columns.has_duplicates:
        raise ValueError("Duplicate variable names")
    for name, series in master.items():
        audit.append({"variable":name,"observations":int(series.count()),"missing":int(series.isna().sum()),
                      "first":str(series.first_valid_index()) if series.count() else "",
                      "last":str(series.last_valid_index()) if series.count() else "",
                      "missing_months":";".join(str(m) for m in series.index[series.isna()])})
        print(f"{name}: {series.count()}/{len(MONTHS)}")
    master.index.name = "month"
    u.to_csv(OUT/"tuik_monthly.csv",index_label="month",encoding="utf-8-sig")
    c.to_csv(OUT/"tcmb_monthly.csv",index_label="month",encoding="utf-8-sig")
    master.to_csv(OUT/"master_dataset.csv",encoding="utf-8-sig")
    pd.DataFrame(audit).to_csv(OUT/"data_quality_report.csv",index=False,encoding="utf-8-sig")
    pd.DataFrame(dictionary,columns=["variable","source","unit","selection_or_aggregation"]).to_csv(
        OUT/"data_dictionary.csv",index=False,encoding="utf-8-sig")
    print(f"MASTER: {master.shape[0]} months x {master.shape[1]} numeric columns.")
    print("Saved outputs in data/processed. No rows dropped. No model selected.")
    print("Do not use contemporaneous predictors for real forecasts without checking release dates.")

if __name__ == "__main__":
    main()
