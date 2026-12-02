"""Paths for Project 3. Raw Synthea CSVs are shared with Project 2."""

from pathlib import Path

PROJECT_DIR = Path(__file__).resolve().parents[1]
REPO_DIR = PROJECT_DIR.parent
RAW_DIR = REPO_DIR / "02-hospital-kpi-dashboard" / "data" / "raw"
P2_DOWNLOAD_SCRIPT = REPO_DIR / "02-hospital-kpi-dashboard" / "src" / "download_data.py"
SQL_DIR = PROJECT_DIR / "sql"
DB_PATH = PROJECT_DIR / "data" / "processed" / "clinical.db"
REPORTS_DIR = PROJECT_DIR / "reports"
QUERY_RESULTS_DIR = REPORTS_DIR / "query_results"

BENCHMARK_RUNS = 15      # timed repetitions per variant (median reported)
PREVIEW_ROWS = 10        # rows per query shown in the Markdown results file
