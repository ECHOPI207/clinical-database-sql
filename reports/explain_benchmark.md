# EXPLAIN: before vs after index

SQLite 3.42.0; observations table: 299,255 rows; median of 15 runs each. Query: `sql/07_explain.sql` (latest HbA1c, LOINC 4548-4, for each diabetic patient).

Index: `CREATE INDEX ix_observations_code_patient_time ON observations (code, patient_id, effective_ts);`

## Before (no index on observations.code)
Median time: **4510.74 ms** (76 rows)

```
CO-ROUTINE c
SEARCH conditions USING INDEX ix_conditions_code (code_system=? AND code=?)
USE TEMP B-TREE FOR DISTINCT
SCAN c
CORRELATED SCALAR SUBQUERY 1
SCAN o
USE TEMP B-TREE FOR ORDER BY
```

## After (ix_observations_code_patient_time)
Median time: **0.23 ms** (76 rows)

```
CO-ROUTINE c
SEARCH conditions USING INDEX ix_conditions_code (code_system=? AND code=?)
USE TEMP B-TREE FOR DISTINCT
SCAN c
CORRELATED SCALAR SUBQUERY 1
SEARCH o USING INDEX ix_observations_code_patient_time (code=? AND patient_id=?)
```

**Speed-up: 20003x** (same 76 rows returned).
