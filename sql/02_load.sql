-- =====================================================================
-- 02_load.sql : staging (raw CSV text) -> constrained core tables.
-- Staging tables stg_* are created by src/build_db.py (pandas, all TEXT).
-- Every INSERT filters rows that would violate a constraint, so the load
-- never fails silently and rejected rows are counted in load_audit.
-- Timestamps: '2012-01-23T17:45:28Z' -> '2012-01-23 17:45:28' (UTC).
-- =====================================================================
PRAGMA foreign_keys = ON;

-- ---------- Reference data -------------------------------------------
INSERT INTO organizations (organization_id, name, city, state, zip)
SELECT Id, NAME, CITY, STATE, ZIP FROM stg_organizations;

INSERT INTO providers (provider_id, organization_id, name, gender, specialty)
SELECT p.Id, p.ORGANIZATION, p.NAME, p.GENDER, p.SPECIALITY
FROM stg_providers AS p
WHERE p.ORGANIZATION IN (SELECT organization_id FROM organizations);

INSERT INTO payers (payer_id, name, payer_type)
SELECT Id, NAME,
       CASE WHEN NAME IN ('Medicare', 'Medicaid', 'Dual Eligible') THEN 'Public'
            WHEN NAME = 'NO_INSURANCE' THEN 'Uninsured'
            ELSE 'Private' END
FROM stg_payers;

-- Concepts: one description per (system, code); the most frequent source
-- description wins (ties -> alphabetical). Conflicts are reported by
-- 06_data_quality.sql rather than hidden.
INSERT INTO concepts (code_system, code, description)
WITH raw AS (
    SELECT 'SNOMED CT' AS code_system, CODE AS code, DESCRIPTION AS description FROM stg_encounters
    UNION ALL SELECT 'SNOMED CT', REASONCODE, REASONDESCRIPTION FROM stg_encounters WHERE REASONCODE IS NOT NULL
    UNION ALL SELECT 'SNOMED CT', CODE, DESCRIPTION FROM stg_conditions
    UNION ALL SELECT 'SNOMED CT', CODE, DESCRIPTION FROM stg_procedures
    UNION ALL SELECT 'SNOMED CT', REASONCODE, REASONDESCRIPTION FROM stg_procedures WHERE REASONCODE IS NOT NULL
    UNION ALL SELECT 'SNOMED CT', REASONCODE, REASONDESCRIPTION FROM stg_medications WHERE REASONCODE IS NOT NULL
    UNION ALL SELECT 'RxNorm', CODE, DESCRIPTION FROM stg_medications
    UNION ALL SELECT CASE WHEN CODE GLOB '[0-9]*-[0-9]' THEN 'LOINC'
                          WHEN CODE NOT GLOB '*[^0-9]*' THEN 'SNOMED CT'
                          ELSE 'Synthea-local' END,
                     CODE, DESCRIPTION
              FROM stg_observations
),
counted AS (
    SELECT code_system, code, description, COUNT(*) AS n
    FROM raw GROUP BY code_system, code, description
),
ranked AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY code_system, code
                                 ORDER BY n DESC, description) AS rn
    FROM counted
)
SELECT code_system, code, description FROM ranked WHERE rn = 1;

-- ---------- Patients --------------------------------------------------
INSERT INTO patients (patient_id, birth_date, death_date, first_name, last_name, gender,
                      race, ethnicity, county, state, zip)
SELECT Id, BIRTHDATE, DEATHDATE, FIRST, LAST, GENDER, RACE, ETHNICITY, COUNTY, STATE, ZIP
FROM stg_patients
WHERE BIRTHDATE IS NOT NULL
  AND GENDER IN ('M', 'F')
  AND (DEATHDATE IS NULL OR DEATHDATE >= BIRTHDATE);

-- ---------- Encounters ------------------------------------------------
INSERT INTO encounters (encounter_id, patient_id, organization_id, provider_id, payer_id,
                        encounter_class, start_ts, stop_ts, code_system, code, reason_code,
                        total_claim_cost, payer_coverage)
SELECT e.Id, e.PATIENT, e.ORGANIZATION, e.PROVIDER, e.PAYER, e.ENCOUNTERCLASS,
       replace(replace(e.START, 'T', ' '), 'Z', ''),
       replace(replace(e.STOP, 'T', ' '), 'Z', ''),
       'SNOMED CT', e.CODE, e.REASONCODE,
       CAST(e.TOTAL_CLAIM_COST AS REAL), CAST(e.PAYER_COVERAGE AS REAL)
FROM stg_encounters AS e
WHERE e.PATIENT IN (SELECT patient_id FROM patients)
  AND e.ORGANIZATION IN (SELECT organization_id FROM organizations)
  AND e.PROVIDER IN (SELECT provider_id FROM providers)
  AND e.PAYER IN (SELECT payer_id FROM payers)
  AND (e.STOP IS NULL OR e.STOP >= e.START)
  AND CAST(e.PAYER_COVERAGE AS REAL) BETWEEN 0 AND CAST(e.TOTAL_CLAIM_COST AS REAL);

-- ---------- Conditions ------------------------------------------------
INSERT INTO conditions (patient_id, encounter_id, code_system, code, start_date, stop_date)
SELECT c.PATIENT, c.ENCOUNTER, 'SNOMED CT', c.CODE, c.START, c.STOP
FROM stg_conditions AS c
WHERE c.ENCOUNTER IN (SELECT encounter_id FROM encounters)
  AND c.PATIENT IN (SELECT patient_id FROM patients)
  AND (c.STOP IS NULL OR c.STOP >= c.START);

-- ---------- Observations (exact duplicate rows collapsed) -------------
INSERT INTO observations (patient_id, encounter_id, effective_ts, code_system, code,
                          value_type, value_num, value_text, units)
SELECT o.PATIENT, o.ENCOUNTER, replace(replace(o.DATE, 'T', ' '), 'Z', ''),
       CASE WHEN o.CODE GLOB '[0-9]*-[0-9]' THEN 'LOINC'
            WHEN o.CODE NOT GLOB '*[^0-9]*' THEN 'SNOMED CT'
            ELSE 'Synthea-local' END,
       o.CODE, o.TYPE,
       CASE WHEN o.TYPE = 'numeric' THEN CAST(o.VALUE AS REAL) END,
       CASE WHEN o.TYPE = 'text' THEN o.VALUE END,
       o.UNITS
FROM (SELECT DISTINCT * FROM stg_observations) AS o
WHERE o.PATIENT IN (SELECT patient_id FROM patients)
  AND (o.ENCOUNTER IS NULL OR o.ENCOUNTER IN (SELECT encounter_id FROM encounters))
  AND o.TYPE IN ('numeric', 'text')
  AND o.VALUE IS NOT NULL
  AND (o.TYPE = 'text' OR (o.VALUE <> '' AND o.VALUE NOT GLOB '*[^0-9.eE+-]*'));

-- ---------- Medications -----------------------------------------------
INSERT INTO medications (patient_id, encounter_id, payer_id, code_system, code, start_ts,
                         stop_ts, reason_code, base_cost, payer_coverage, dispenses, total_cost)
SELECT m.PATIENT, m.ENCOUNTER, m.PAYER, 'RxNorm', m.CODE,
       replace(replace(m.START, 'T', ' '), 'Z', ''),
       replace(replace(m.STOP, 'T', ' '), 'Z', ''),
       m.REASONCODE, CAST(m.BASE_COST AS REAL), CAST(m.PAYER_COVERAGE AS REAL),
       CAST(m.DISPENSES AS INTEGER), CAST(m.TOTALCOST AS REAL)
FROM stg_medications AS m
WHERE m.ENCOUNTER IN (SELECT encounter_id FROM encounters)
  AND m.PATIENT IN (SELECT patient_id FROM patients)
  AND m.PAYER IN (SELECT payer_id FROM payers)
  AND (m.STOP IS NULL OR m.STOP >= m.START);

-- ---------- Procedures ------------------------------------------------
INSERT INTO procedures (patient_id, encounter_id, performed_ts, code_system, code,
                        reason_code, base_cost)
SELECT p.PATIENT, p.ENCOUNTER, replace(replace(p.DATE, 'T', ' '), 'Z', ''), 'SNOMED CT',
       p.CODE, p.REASONCODE, CAST(p.BASE_COST AS REAL)
FROM stg_procedures AS p
WHERE p.ENCOUNTER IN (SELECT encounter_id FROM encounters)
  AND p.PATIENT IN (SELECT patient_id FROM patients);

-- ---------- Audit: staged vs loaded rows ------------------------------
INSERT INTO load_audit (table_name, rows_staged, rows_loaded)
VALUES
  ('organizations', (SELECT COUNT(*) FROM stg_organizations), (SELECT COUNT(*) FROM organizations)),
  ('providers',     (SELECT COUNT(*) FROM stg_providers),     (SELECT COUNT(*) FROM providers)),
  ('payers',        (SELECT COUNT(*) FROM stg_payers),        (SELECT COUNT(*) FROM payers)),
  ('patients',      (SELECT COUNT(*) FROM stg_patients),      (SELECT COUNT(*) FROM patients)),
  ('encounters',    (SELECT COUNT(*) FROM stg_encounters),    (SELECT COUNT(*) FROM encounters)),
  ('conditions',    (SELECT COUNT(*) FROM stg_conditions),    (SELECT COUNT(*) FROM conditions)),
  ('observations',  (SELECT COUNT(*) FROM stg_observations),  (SELECT COUNT(*) FROM observations)),
  ('medications',   (SELECT COUNT(*) FROM stg_medications),   (SELECT COUNT(*) FROM medications)),
  ('procedures',    (SELECT COUNT(*) FROM stg_procedures),    (SELECT COUNT(*) FROM procedures));
