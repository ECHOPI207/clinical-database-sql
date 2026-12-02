"""EXPLAIN QUERY PLAN and timing for one query, before and after an index.

Runs on a temporary copy of the database so the built database is untouched.
Writes reports/explain_benchmark.md. Timings are machine-dependent; the
plan change (SCAN -> SEARCH USING INDEX) is the reproducible part.
Usage (from the project folder):  python src/benchmark_index.py
"""

from __future__ import annotations

import shutil
import sqlite3
import statistics
import tempfile
import time
from pathlib import Path

from config import BENCHMARK_RUNS, DB_PATH, REPORTS_DIR, SQL_DIR

INDEX_NAME = "ix_observations_code_patient_time"
INDEX_DDL = f"CREATE INDEX {INDEX_NAME} ON observations (code, patient_id, effective_ts)"


def load_query() -> str:
    """Return the benchmark query without comment lines."""
    text = (SQL_DIR / "07_explain.sql").read_text(encoding="utf-8")
    return "\n".join(line for line in text.splitlines() if not line.startswith("--")).strip()


def plan(con: sqlite3.Connection, sql: str) -> list[str]:
    """EXPLAIN QUERY PLAN rows as readable strings."""
    return [row[3] for row in con.execute(f"EXPLAIN QUERY PLAN {sql}")]


def median_ms(con: sqlite3.Connection, sql: str) -> tuple[float, int]:
    """Median wall time (ms) over BENCHMARK_RUNS runs, plus the row count."""
    times, rows = [], 0
    for _ in range(BENCHMARK_RUNS):
        start = time.perf_counter()
        rows = len(con.execute(sql).fetchall())
        times.append(1000 * (time.perf_counter() - start))
    return statistics.median(times), rows


def measure(con: sqlite3.Connection, sql: str, label: str) -> dict:
    ms, rows = median_ms(con, sql)
    return {"label": label, "plan": plan(con, sql), "median_ms": ms, "rows": rows}


def main() -> None:
    """Benchmark without and with the index on a scratch copy of the database."""
    sql = load_query()
    with tempfile.TemporaryDirectory() as tmp:
        copy = Path(tmp) / "bench.db"
        shutil.copy(DB_PATH, copy)
        con = sqlite3.connect(copy)
        con.execute(f"DROP INDEX IF EXISTS {INDEX_NAME}")
        con.execute("ANALYZE")
        before = measure(con, sql, "Before (no index on observations.code)")
        con.execute(INDEX_DDL)
        con.execute("ANALYZE")
        after = measure(con, sql, f"After ({INDEX_NAME})")
        n_obs = con.execute("SELECT COUNT(*) FROM observations").fetchone()[0]
        con.close()

    speedup = before["median_ms"] / after["median_ms"]
    lines = ["# EXPLAIN: before vs after index\n",
             f"SQLite {sqlite3.sqlite_version}; observations table: {n_obs:,} rows; "
             f"median of {BENCHMARK_RUNS} runs each. Query: `sql/07_explain.sql` "
             "(latest HbA1c, LOINC 4548-4, for each diabetic patient).\n",
             f"Index: `{INDEX_DDL};`\n"]
    for r in (before, after):
        lines += [f"## {r['label']}", f"Median time: **{r['median_ms']:.2f} ms** ({r['rows']} rows)\n",
                  "```", *r["plan"], "```\n"]
    lines.append(f"**Speed-up: {speedup:.0f}x** (same {after['rows']} rows returned).\n")
    REPORTS_DIR.mkdir(parents=True, exist_ok=True)
    (REPORTS_DIR / "explain_benchmark.md").write_text("\n".join(lines), encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
