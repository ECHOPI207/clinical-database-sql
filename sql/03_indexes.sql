-- =====================================================================
-- 03_indexes.sql : indexes on foreign keys and common filter/sort paths.
-- SQLite does not index foreign keys automatically.
-- =====================================================================
CREATE INDEX IF NOT EXISTS ix_providers_org          ON providers (organization_id);
CREATE INDEX IF NOT EXISTS ix_encounters_patient     ON encounters (patient_id, start_ts);
CREATE INDEX IF NOT EXISTS ix_encounters_class_start ON encounters (encounter_class, start_ts);
CREATE INDEX IF NOT EXISTS ix_encounters_payer       ON encounters (payer_id);
CREATE INDEX IF NOT EXISTS ix_encounters_org         ON encounters (organization_id);
CREATE INDEX IF NOT EXISTS ix_conditions_patient     ON conditions (patient_id);
CREATE INDEX IF NOT EXISTS ix_conditions_code        ON conditions (code_system, code);
CREATE INDEX IF NOT EXISTS ix_conditions_encounter   ON conditions (encounter_id);
CREATE INDEX IF NOT EXISTS ix_observations_encounter ON observations (encounter_id);
-- Covers "latest value of LOINC X per patient" (benchmarked in 07_explain.sql)
CREATE INDEX IF NOT EXISTS ix_observations_code_patient_time
    ON observations (code, patient_id, effective_ts);
CREATE INDEX IF NOT EXISTS ix_medications_patient    ON medications (patient_id, start_ts);
CREATE INDEX IF NOT EXISTS ix_medications_encounter  ON medications (encounter_id);
CREATE INDEX IF NOT EXISTS ix_procedures_encounter   ON procedures (encounter_id);
CREATE INDEX IF NOT EXISTS ix_procedures_patient     ON procedures (patient_id);

ANALYZE;   -- refresh planner statistics (sqlite_stat1)
