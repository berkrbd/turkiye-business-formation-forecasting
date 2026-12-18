"""Check the inputs and monthly target required by the IE310 analysis.

Run from any directory: python scripts/check_data_readiness.py
Checks presence and basic CSV consistency, not source correctness or release dates.
"""
import csv
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def expected_months():
    return [f"{y}-{m:02d}" for y in range(2010, 2027)
            for m in range(1, (10 if y == 2026 else 12) + 1)]


def audit(root):
    problems = []
    months = expected_months()
    tobb = root / "data/raw/tobb"
    # Match the alternative filenames accepted by prepare_data.py as well.
    sys.path.insert(0, str(root / "scripts"))
    try:
        from prepare_data import month_of_file
    except (ImportError, ModuleNotFoundError):
        month_of_file = None
    found = set()
    for p in tobb.glob("*.xls*"):
        if not p.is_file() or p.stat().st_size == 0:
            continue
        stem = re.sub(r"^\d+_", "", p.stem)
        if month_of_file:
            try:
                month = month_of_file(p.name)
                if month is not None:
                    found.add(str(month))
            except (ValueError, TypeError):
                pass
        elif re.fullmatch(r"\d{4}-\d{2}", stem):
            found.add(stem)
    missing = [m for m in months if m not in found]
    print(f"TOBB workbooks: {len(months) - len(missing)}/{len(months)} months present")
    if not month_of_file:
        print("Note: pandas unavailable; only YYYY-MM workbook names checked.")
    if missing:
        problems.append("Missing TOBB months: " + ", ".join(missing))

    evds = root / "data/raw/tcmb/evds_missing_monthly.csv"
    if not evds.is_file() or not evds.stat().st_size:
        problems.append("Missing or empty: data/raw/tcmb/evds_missing_monthly.csv")
    master = root / "data/processed/master_dataset.csv"
    if not master.is_file() or not master.stat().st_size:
        problems.append("Missing or empty: data/processed/master_dataset.csv")
    else:
        with master.open(encoding="utf-8-sig", newline="") as f:
            reader = csv.DictReader(f)
            if not {"month", "companies_founded"}.issubset(reader.fieldnames or []):
                problems.append("Master CSV needs month and companies_founded columns")
            else:
                rows = list(reader)
                actual = [r["month"] for r in rows]
                if actual != months:
                    problems.append("Master months are incomplete, duplicated, or out of order")
                invalid = []
                for row in rows:
                    value = row["companies_founded"]
                    try:
                        n = float(value)
                        if not (n >= 0 and n.is_integer()):
                            raise ValueError
                    except (TypeError, ValueError):
                        invalid.append(row["month"])
                if invalid:
                    problems.append("Invalid or missing target counts: " + ", ".join(invalid))
                print(f"Master CSV: {len(rows)} rows")
    for item in problems:
        print("ISSUE: " + item)
    if not problems:
        print("Basic presence and target checks passed. Validate sources and predictor availability separately.")
    else:
        print("Next: recover missing inputs and run scripts/prepare_data.py; then rerun this check.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(audit(ROOT))
