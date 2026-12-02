"""Build the SQLite clinical database end to end.

Order:
  1. 01_schema.sql            core tables with PK/FK/NOT NULL/CHECK constraints
  2. stage raw CSVs           stg_* tables (all TEXT, no constraints)
  3. 06_data_quality.sql      checks on the raw staging data  -> reports/
  4. 02_load.sql              staging -> core, filtering invalid rows; load_audit
  5. 03_indexes.sql, 04_views.sql
  6. PRAGMA foreign_key_check / integrity_check on the finished database
  7. drop staging tables, VACUUM

Raw data: the Synthea CSVs downloaded by Project 2 (reused, not duplicated).
Usage (from the project folder):  python src/build_db.py
"""

from __future__ import annotations

import sqlite3
import subprocess
import sys

import pandas as pd

from config import DB_PATH, RAW_DIR, REPORTS_DIR, SQL_DIR, P2_DOWNLOAD_SCRIPT

SOURCE_TABLES = ("organizations", "providers", "payers", "patients", "encounters",
                 "conditions", "observations", "medications", "procedures")


def ensure_raw_data() -> None:
    """Download the Synthea CSVs via Project 2's script if they are missing."""
    if not all((RAW_DIR / f"{t}.csv").exists() for t in SOURCE_TABLES):
        subprocess.run([sys.executable, str(P2_DOWNLOAD_SCRIPT)], check=True)


def run_sql_file(con: sqlite3.Connection, name: str) -> None:
    """Execute every statement in a .sql file."""
    con.executescript((SQL_DIR / name).read_text(encoding="utf-8"))


def stage_csvs(con: sqlite3.Connection) -> None:
    """Load each raw CSV unchanged into a TEXT-only staging table."""
    for table in SOURCE_TABLES:
        frame = pd.read_csv(RAW_DIR / f"{table}.csv", dtype=str)
        frame.to_sql(f"stg_{table}", con, index=False, if_exists="replace")


def run_query_file(con: sqlite3.Connection, name: str) -> pd.DataFrame:
    """Run a single-statement SELECT file and return the result."""
    return pd.read_sql_query((SQL_DIR / name).read_text(encoding="utf-8"), con)


def post_load_integrity(con: sqlite3.Connection) -> pd.DataFrame:
    """Engine-level checks on the finished database."""
    fk_violations = len(con.execute("PRAGMA foreign_key_check").fetchall())
    integrity = con.execute("PRAGMA integrity_check").fetchone()[0]
    return pd.DataFrame({"check": ["PRAGMA foreign_key_check (violations)",
                                   "PRAGMA integrity_check"],
                         "result": [fk_violations, integrity]})


def drop_staging(con: sqlite3.Connection) -> None:
    for table in SOURCE_TABLES:
        con.execute(f"DROP TABLE IF EXISTS stg_{table}")
    con.commit()
    con.execute("VACUUM")


def main() -> None:
    """Rebuild the database from scratch and write the quality reports."""
    ensure_raw_data()
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    DB_PATH.unlink(missing_ok=True)
    REPORTS_DIR.mkdir(parents=True, exist_ok=True)

    con = sqlite3.connect(DB_PATH)
    con.execute("PRAGMA foreign_keys = ON")
    run_sql_file(con, "01_schema.sql")
    stage_csvs(con)

    quality = run_query_file(con, "06_data_quality.sql")
    quality.to_csv(REPORTS_DIR / "data_quality_checks.csv", index=False)

    run_sql_file(con, "02_load.sql")
    run_sql_file(con, "03_indexes.sql")
    run_sql_file(con, "04_views.sql")
    audit = pd.read_sql_query("SELECT * FROM load_audit", con)
    audit.to_csv(REPORTS_DIR / "load_audit.csv", index=False)
    integrity = post_load_integrity(con)
    integrity.to_csv(REPORTS_DIR / "post_load_integrity.csv", index=False)

    drop_staging(con)
    con.close()
    print(quality.to_string(index=False), "\n")
    print(audit.to_string(index=False), "\n")
    print(integrity.to_string(index=False))
    print(f"\nDatabase: {DB_PATH} ({DB_PATH.stat().st_size / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
