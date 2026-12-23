"""Paths for the clinical database project. Raw Synthea CSVs are downloaded by src/download_data.py."""

import os
from pathlib import Path

PROJECT_DIR = Path(__file__).resolve().parents[1]
REPO_DIR = PROJECT_DIR.parent
RAW_DIR = Path(os.environ.get("P7_RAW_DIR", PROJECT_DIR / "data" / "raw"))
DOWNLOAD_SCRIPT = PROJECT_DIR / "src" / "download_data.py"
# Optional. The cross-check no longer depends on this file: src/python_kpis.py
# recomputes the KPI in this repository. When the dashboard project happens to be
# on the same disk, its numbers are reported alongside as a third opinion.
KPI_RESULTS = Path(os.environ.get(
    "P10_KPI_RESULTS",
    PROJECT_DIR.parent / "hospital-kpi-dashboard" / "reports" / "kpi_results.json"))
SQL_DIR = PROJECT_DIR / "sql"
DB_PATH = PROJECT_DIR / "data" / "processed" / "clinical.db"
REPORTS_DIR = PROJECT_DIR / "reports"
QUERY_RESULTS_DIR = REPORTS_DIR / "query_results"

BENCHMARK_RUNS = 15      # timed repetitions per variant (median reported)
PREVIEW_ROWS = 10        # rows per query shown in the Markdown results file
