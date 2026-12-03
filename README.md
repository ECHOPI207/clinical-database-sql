# Clinical Database & SQL Analytics

[![CI](https://github.com/ECHOPI207/clinical-database-sql/actions/workflows/ci.yml/badge.svg)](https://github.com/ECHOPI207/clinical-database-sql/actions/workflows/ci.yml)

A normalized clinical database over 299k coded observations, with every headline number cross-checked in SQL and Python.

## What it does
Builds a SQLite clinical database from a Synthea export (patients, encounters, conditions, observations, medications, procedures) with concepts keyed by `(code_system, code)` — SNOMED CT, LOINC and RxNorm kept explicit, no ICD claimed where none exists — then answers 15 analytical questions in SQL and proves the answers twice.

## Key results (executed)
- Scale: 1,171 patients · 53,346 encounters · 8,376 conditions · **299,255 observations** · 42,984 medications · 34,981 procedures.
- **SQL ↔ Python cross-check exact:** 1,102 index stays, 373 readmissions — identical from both engines.
- Views: `vw_encounter_facts` (53,346), `vw_inpatient_stays` (1,838), `vw_patient_summary` (1,171).
- Measured index optimization with `EXPLAIN QUERY PLAN` before/after (`reports/explain_benchmark.md`).
- Deterministic rebuild: `src/build_db.py` regenerates the database from the raw export.

## Reproduce

The schema figure needs the Graphviz `dot` program (`apt install graphviz` / `brew install graphviz`); no Python package is required for it.
```bash
pip install -r requirements.txt
# place the Synthea CSV export in data/raw/ (see README in data/)
python src/build_db.py        # schema + load -> data/processed/clinical.db
python src/run_analytics.py   # 15 queries -> reports/query_results/
python src/benchmark_index.py # EXPLAIN benchmark
```

## Layout
- `sql/` — schema, load, indexes, views, analytics, data-quality, explain
- `src/` — build, analytics, benchmark, orchestration
- `reports/` — query results, load audit, DQ checks, cross-check

---

**Author:** Mohamed Mostafa Mohamed — Health & Biomedical Informatics
**Portfolio:** https://echopi207.github.io/biomedical-informatics-portfolio/
