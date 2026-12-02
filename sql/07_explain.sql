-- =====================================================================
-- 07_explain.sql : the "heavy" query used for the index benchmark.
-- Latest HbA1c (LOINC 4548-4) for every diabetic patient
-- (SNOMED CT 44054006). Run by src/benchmark_index.py twice:
--   (a) WITHOUT ix_observations_code_patient_time  -> full scan of observations
--   (b) WITH    ix_observations_code_patient_time  -> index search
-- =====================================================================
SELECT c.patient_id,
       (SELECT o.value_num
        FROM observations AS o
        WHERE o.code = '4548-4' AND o.patient_id = c.patient_id
        ORDER BY o.effective_ts DESC
        LIMIT 1) AS latest_hba1c_pct
FROM (SELECT DISTINCT patient_id FROM conditions
      WHERE code_system = 'SNOMED CT' AND code = '44054006') AS c;
