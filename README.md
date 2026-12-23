# Clinical Database & SQL Analytics

[![CI](https://github.com/ECHOPI207/clinical-database-sql/actions/workflows/ci.yml/badge.svg)](https://github.com/ECHOPI207/clinical-database-sql/actions/workflows/ci.yml)

A normalized clinical database over 299k coded observations, with every headline number cross-checked in SQL and Python.

## What it does
Builds a SQLite clinical database from a Synthea export (patients, encounters, conditions, observations, medications, procedures) with concepts keyed by `(code_system, code)` — SNOMED CT, LOINC and RxNorm kept explicit, no ICD claimed where none exists — then answers 15 analytical questions in SQL and proves the answers twice.

## Key results (executed)
- Scale: 1,171 patients · 53,346 encounters · 8,376 conditions · **299,255 observations** · 42,984 medications · 34,981 procedures.
- **SQL ↔ Python cross-check:** 1,102 index stays and 373 readmissions, identical from the SQL
  views and from `src/python_kpis.py`. Both read the same Synthea export, so the check runs on a
  fresh clone. Agreement between two implementations is all it shows; the definition itself is
  not a CMS measure, as the section below sets out.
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

## What the numbers do and do not mean

**The cross-check.** `sql/04_views.sql` and `src/python_kpis.py` implement one definition two
ways and must land on the same pair of numbers. Until now the Python side was read from a JSON
file in a sibling folder on the author's disk, so on any other machine the check printed
"skipped" and the committed result went unchallenged. The pandas implementation now lives here.
The boundaries it turns on — a gap of exactly 30 days counting while 31 does not, death on the
discharge day removing an index stay, the window judged on the index start while the
look-forward reaches past it — are pinned in `tests/test_python_kpis.py`, which needs no data.

**1,102 against 1,103.** The headline counts index stays whose *start* falls in 2010-2019. Q04
groups by *discharge* year, so its `discharges` column sums to 1,103. Neither is wrong; they are
different grouping keys, and a stay that crosses a year boundary falls on either side of them.

**Not a CMS measure.** The CMS hospital-wide readmission measure excludes discharges against
medical advice, transfers to another acute-care hospital and planned readmissions, and covers
Medicare fee-for-service patients aged 65 and over. None of those exclusions is applied here, and
a Synthea export carries no planned-readmission marker, so these numbers are not comparable to a
published readmission rate.

## Layout
- `sql/` — schema, load, indexes, views, analytics, data-quality, explain
- `src/` — build, analytics, benchmark, orchestration, and the pandas side of the cross-check
- `reports/` — query results, load audit, DQ checks, cross-check

---

**Author:** Mohamed Mostafa Mohamed — Health & Biomedical Informatics
**Portfolio:** https://echopi207.github.io/biomedical-informatics-portfolio/
