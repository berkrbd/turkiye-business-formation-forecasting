# EVDS data dictionary — v1 (2026-12-12)

Sources: uploaded EVDS series candidates, download audit and monthly candidate CSVs, plus original manually exported Excel workbooks. Sample 2014-01–2026-10 (154 months). 301 queried series; 278 successful, 23 failed. All main candidates below have 154 nonmissing observations. This is a candidate dictionary, not final model selection.

| Variable | EVDS code | Unit | Role / handling |
|---|---|---|---|
| Total registered formations | TP.AC2.TOP.A | count | Raw target; includes cooperatives approximately by component reconciliation |
| Cooperative formations | TP.AC2.KOP.A | count | Subtract from total for company-only candidate |
| Total closures | TP.KAP2.TOP.A | count | Lagged candidate |
| Cooperative closures | TP.KAP2.KOP.A | count | Subtract for company-only closure measure |
| Joint-stock formations | TP.AC2.ANO.A | count | Legal-form analysis |
| Limited formations | TP.AC2.LTD.A | count | Legal-form analysis |
| Total formation capital | TP.AC2.TOP.S | nominal TL | Supplementary; deflate before comparison |
| Real sector confidence | TP.GY1.N2 | index | Raw |
| Real sector confidence SA | TP.GY1.N2.MA | index | Alternative |
| Production expectations | TP.GY4.N2 | index | Next 3 months |
| Employment expectations | TP.GY5.N2 | index | Next 3 months |
| Fixed investment expenditure | TP.GY8.N2 | index | Candidate |
| General business situation | TP.GY9.N2 | index | Candidate |
| Economic confidence | TP.EKONGUV.EKGE | index | Composite; avoid redundant components |
| Consumer confidence | TP.TG2.Y01 | index | Candidate |
| Household financial expectations | TP.TG2.Y03 | index | Next 12 months |
| General economic expectations | TP.TG2.Y05 | index | Next 12 months |
| Unemployment expectations | TP.TG2.Y06 | index | Next 12 months; not actual unemployment |
| Commercial loan interest | TP.KTF18 | percent | Weekly flow rate; monthly arithmetic average; exact label absent in API metadata, manual selection indicates excluding corporate overdrafts/cards |
| Industrial production | TP.TSANAY2021.BCD | index | Raw total |
| Industrial production CA | TP.TSANAYTKVM2021.BCD | index | Calendar adjusted alternative |
| Industrial production SA/CA | TP.TSANAYMT2021.BCD | index | Seasonal/calendar adjusted alternative |
| CPI general | TP.TUKFIY2025.GENEL | index 2025=100 | Derive monthly/yearly inflation |
| CPI old base | TP.GENENDEKS.T1 | index 2003=100 | Alternative; do not concatenate levels |
| CPI SA | TP.TUKFIYARND.OKTG01 | index | Alternative |
| Manufacturing capacity utilization | TP.KKO2.IS.TOP | percent | Raw |
| Manufacturing capacity utilization SA | TP.KKO.MA | percent | Alternative |
| USD/TRY buying rate | TP.DK.USD.A.YTL | TRY/USD | Daily to monthly average |
| Policy rate | TP.BISPOLFAIZ.TUR | percent | BIS Türkiye series; verify timing and aggregation |
| Services confidence | TP.HIZMSEKT.HSGE | index | Sector extension; check coverage |
| Retail confidence | TP.PARKTICEND.PTSGE | index | Sector extension; check coverage |
| Construction confidence | TP.INSATSEKGUV.ISGE | index | Sector extension; check coverage |

## Manual/API validation
Read Excel rows with openpyxl reset_dimensions(): exported worksheet dimensions incorrectly report A1 only. Normalize underscore codes to dots, monthly dates to YYYY-MM, and average weekly interest observations by month. Compare nonmissing overlapping observations with relative tolerance 1e-6 and absolute tolerance 1e-5.

| Manual file | Matching API columns | Compared values | Differences |
|---|---:|---:|---:|
| EVDS_12-12-2026(1).xlsx | 18 | 2054 | 0 |
| Ekonomik Güven Endeksi(1).xlsx | 1 | 154 | 0 |
| Reel Kesim Güven Endeksi(1).xlsx | 9 | 1350 | 0 |
| Reel Kesim Güven-Arındılılmış(1).xlsx | 9 | 1386 | 0 |
| Sanayi Üretim Endeksi.xlsx | 1 | 154 | 0 |
| Sanayi Üretim-Arındırılmış(1).xlsx | 1 | 151 | 0 |
| Sanayi Üretim-Takvim Arındırılmış.xlsx | 1 | 151 | 0 |
| Ticari Kredi Faiz(1).xlsx | 1 | 154 | 0 |
| TÜFE(2).xlsx | 3 | 462 | 0 |
| Tüketici Güven(1).xlsx | 4 | 616 | 0 |
| İmalat Kapasite(1).xlsx | 4 | 600 | 0 |
| İmalat Kapasite-Arınmış(1).xlsx | 1 | 154 | 0 |
| USD-TRY(1).xlsx | 1 | 154 | 0 (but wrong series: KKO.MA) |

Manual USD export is mislabeled; use API dollar series. Unmatched manual sector/subgroup columns have not been validated. No missing values imputed. Total openings equal sum of legal-form counts including cooperatives in 152/154 months when missing components treated as zero for this diagnostic only; difference of one in remaining two months. Company-only target candidate = total minus cooperatives; confirm TOBB methodology before finalizing.

## Outstanding
- Actual unemployment: archive candidates contain only one usable month or failed. Commercial credit stock: no candidates discovered. Obtain targeted series if needed.
- Sectoral formations: TOBB archive; separate from confidence indicators and legal forms.
- Confirm release calendars, units/base years, revision policies, and real-time availability. Forecast predictors must be observable at forecast origin; avoid contemporaneous leakage.
- Exclude foreign-country CPI and policy rates, archive overlaps and redundant raw/adjusted variants from the main candidate set. Use training-only model selection and chronological holdout.
- Full machine-readable catalog and audit remain the authoritative detailed source files; this document summarizes project-relevant candidates. No final model has been fitted.
