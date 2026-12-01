"""Generate the public holidays seed for dbt from the python-holidays package."""

import csv
from pathlib import Path

import holidays

REPO_ROOT = Path(__file__).resolve().parents[1]
OUTPUT = REPO_ROOT / "hotel_rm" / "seeds" / "public_holidays.csv"


def main():
    portugal = holidays.country_holidays("PT", years=range(2015, 2018))
    rows = sorted(portugal.items())

    with OUTPUT.open("w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(["holiday_date", "country", "holiday_name"])
        for day, name in rows:
            writer.writerow([day.isoformat(), "PT", name])

    print(f"Wrote {len(rows)} holidays to {OUTPUT}")


if __name__ == "__main__":
    main()