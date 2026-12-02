"""One command: build the database, run all analytics, benchmark the index,
and cross-check the SQL views against Project 2's Python KPIs.

Usage (from the project folder):  python src/run_all.py
"""

from __future__ import annotations

import json
import sqlite3

import benchmark_index
import build_db
import run_analytics
from config import DB_PATH, REPO_DIR, REPORTS_DIR

P2_RESULTS = REPO_DIR / "02-hospital-kpi-dashboard" / "reports" / "kpi_results.json"

VIEW_CHECK_SQL = """
SELECT SUM(readmit_eligible) AS index_stays,
       SUM(readmit_30d)      AS readmissions_30d
FROM vw_inpatient_stays
WHERE start_ts >= '2010-01-01' AND start_ts < '2020-01-01'
"""


def cross_check_views() -> dict:
    """Compare vw_inpatient_stays with the Project 2 readmission KPI, if available."""
    con = sqlite3.connect(DB_PATH)
    stays, readmits = con.execute(VIEW_CHECK_SQL).fetchone()
    view_counts = {name: con.execute(f"SELECT COUNT(*) FROM {name}").fetchone()[0]
                   for name in ("vw_encounter_facts", "vw_inpatient_stays", "vw_patient_summary")}
    con.close()
    result = {"sql_index_stays": stays, "sql_readmissions_30d": readmits, "view_rows": view_counts}
    if P2_RESULTS.exists():
        p2 = json.loads(P2_RESULTS.read_text())
        result["python_index_stays"] = p2["index_stays"]
        result["python_readmissions_30d"] = p2["readmissions_30d"]
        result["match"] = (stays, readmits) == (p2["index_stays"], p2["readmissions_30d"])
    return result


def main() -> None:
    build_db.main()
    run_analytics.main()
    benchmark_index.main()
    check = cross_check_views()
    (REPORTS_DIR / "cross_check.json").write_text(json.dumps(check, indent=2))
    print(json.dumps(check, indent=2))


if __name__ == "__main__":
    main()
