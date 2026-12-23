"""One command: build the database, run all analytics, benchmark the index,
and cross-check the SQL views against an independent pandas implementation.

Usage (from the project folder):  python src/run_all.py
"""

from __future__ import annotations

import json
import sqlite3

import benchmark_index
import build_db
import make_erd
import python_kpis
import run_analytics
from config import DB_PATH, KPI_RESULTS, REPORTS_DIR


VIEW_CHECK_SQL = """
SELECT SUM(readmit_eligible) AS index_stays,
       SUM(readmit_30d)      AS readmissions_30d
FROM vw_inpatient_stays
WHERE start_ts >= '2010-01-01' AND start_ts < '2020-01-01'
"""


def cross_check_views() -> dict:
    """Compare vw_inpatient_stays with the pandas implementation in python_kpis.

    Both read the same Synthea export, so this runs on a fresh clone. The older
    version read a JSON file from a sibling repository and printed "skipped"
    when it was not there, which on any machine but the author's meant the
    committed result was never challenged.
    """
    con = sqlite3.connect(DB_PATH)
    stays, readmits = con.execute(VIEW_CHECK_SQL).fetchone()
    view_counts = {name: con.execute(f"SELECT COUNT(*) FROM {name}").fetchone()[0]
                   for name in ("vw_encounter_facts", "vw_inpatient_stays", "vw_patient_summary")}
    con.close()

    python_counts = python_kpis.readmission_counts()
    result = {
        "sql_index_stays": stays,
        "sql_readmissions_30d": readmits,
        "python_index_stays": python_counts["index_stays"],
        "python_readmissions_30d": python_counts["readmissions_30d"],
        "match": (stays, readmits) == (python_counts["index_stays"],
                                       python_counts["readmissions_30d"]),
        "view_rows": view_counts,
    }

    # Optional third opinion: the dashboard project's own KPI file, when it
    # happens to be on the same disk. Its absence changes nothing.
    if KPI_RESULTS.exists():
        dashboard = json.loads(KPI_RESULTS.read_text())
        result["dashboard_index_stays"] = dashboard["index_stays"]
        result["dashboard_readmissions_30d"] = dashboard["readmissions_30d"]
        result["dashboard_match"] = (stays, readmits) == (dashboard["index_stays"],
                                                          dashboard["readmissions_30d"])
    return result


def main() -> None:
    build_db.main()
    make_erd.main()
    run_analytics.main()
    benchmark_index.main()
    check = cross_check_views()
    (REPORTS_DIR / "cross_check.json").write_text(json.dumps(check, indent=2))
    print(json.dumps(check, indent=2))


if __name__ == "__main__":
    main()
