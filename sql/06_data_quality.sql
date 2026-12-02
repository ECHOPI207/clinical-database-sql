-- =====================================================================
-- 06_data_quality.sql : checks run on the STAGING tables (raw source,
-- before constraints). Each row = one check and its failing-row count.
-- Run by src/build_db.py BEFORE 02_load.sql. A post-load integrity check
-- (PRAGMA foreign_key_check / integrity_check) is run afterwards.
-- =====================================================================
WITH data_end AS (SELECT MAX(START) AS ts FROM stg_encounters)

-- ---------- Duplicate identifiers ------------------------------------
SELECT 'duplicate id' AS category, 'patients' AS table_name, 'Id' AS detail,
       COUNT(*) - COUNT(DISTINCT Id) AS failing_rows FROM stg_patients
UNION ALL SELECT 'duplicate id', 'encounters', 'Id', COUNT(*) - COUNT(DISTINCT Id) FROM stg_encounters
UNION ALL SELECT 'duplicate id', 'providers', 'Id', COUNT(*) - COUNT(DISTINCT Id) FROM stg_providers
UNION ALL SELECT 'duplicate id', 'organizations', 'Id', COUNT(*) - COUNT(DISTINCT Id) FROM stg_organizations
UNION ALL SELECT 'duplicate id', 'payers', 'Id', COUNT(*) - COUNT(DISTINCT Id) FROM stg_payers
UNION ALL SELECT 'duplicate row', 'observations', 'exact duplicate rows (all columns)',
       COUNT(*) - (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM stg_observations)) FROM stg_observations
UNION ALL SELECT 'duplicate row', 'conditions', 'exact duplicate rows (all columns)',
       COUNT(*) - (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM stg_conditions)) FROM stg_conditions

-- ---------- Orphan foreign keys --------------------------------------
UNION ALL SELECT 'orphan FK', 'encounters', 'PATIENT not in patients',
       COUNT(*) FROM stg_encounters WHERE PATIENT NOT IN (SELECT Id FROM stg_patients)
UNION ALL SELECT 'orphan FK', 'encounters', 'PROVIDER not in providers',
       COUNT(*) FROM stg_encounters WHERE PROVIDER NOT IN (SELECT Id FROM stg_providers)
UNION ALL SELECT 'orphan FK', 'encounters', 'ORGANIZATION not in organizations',
       COUNT(*) FROM stg_encounters WHERE ORGANIZATION NOT IN (SELECT Id FROM stg_organizations)
UNION ALL SELECT 'orphan FK', 'encounters', 'PAYER not in payers',
       COUNT(*) FROM stg_encounters WHERE PAYER NOT IN (SELECT Id FROM stg_payers)
UNION ALL SELECT 'orphan FK', 'providers', 'ORGANIZATION not in organizations',
       COUNT(*) FROM stg_providers WHERE ORGANIZATION NOT IN (SELECT Id FROM stg_organizations)
UNION ALL SELECT 'orphan FK', 'conditions', 'ENCOUNTER not in encounters',
       COUNT(*) FROM stg_conditions WHERE ENCOUNTER NOT IN (SELECT Id FROM stg_encounters)
UNION ALL SELECT 'orphan FK', 'observations', 'ENCOUNTER (non-null) not in encounters',
       COUNT(*) FROM stg_observations
       WHERE ENCOUNTER IS NOT NULL AND ENCOUNTER NOT IN (SELECT Id FROM stg_encounters)
UNION ALL SELECT 'orphan FK', 'medications', 'ENCOUNTER not in encounters',
       COUNT(*) FROM stg_medications WHERE ENCOUNTER NOT IN (SELECT Id FROM stg_encounters)
UNION ALL SELECT 'orphan FK', 'procedures', 'ENCOUNTER not in encounters',
       COUNT(*) FROM stg_procedures WHERE ENCOUNTER NOT IN (SELECT Id FROM stg_encounters)

-- ---------- Impossible dates ------------------------------------------
UNION ALL SELECT 'impossible date', 'patients', 'DEATHDATE before BIRTHDATE',
       COUNT(*) FROM stg_patients WHERE DEATHDATE < BIRTHDATE
UNION ALL SELECT 'impossible date', 'patients', 'BIRTHDATE after last encounter in file',
       COUNT(*) FROM stg_patients, data_end WHERE BIRTHDATE > substr(data_end.ts, 1, 10)
UNION ALL SELECT 'impossible date', 'encounters', 'STOP before START',
       COUNT(*) FROM stg_encounters WHERE STOP < START
UNION ALL SELECT 'impossible date', 'encounters', 'START before patient BIRTHDATE',
       COUNT(*) FROM stg_encounters AS e JOIN stg_patients AS p ON p.Id = e.PATIENT
       WHERE substr(e.START, 1, 10) < p.BIRTHDATE
UNION ALL SELECT 'impossible date', 'encounters', 'START after patient DEATHDATE',
       COUNT(*) FROM stg_encounters AS e JOIN stg_patients AS p ON p.Id = e.PATIENT
       WHERE p.DEATHDATE IS NOT NULL AND substr(e.START, 1, 10) > p.DEATHDATE
UNION ALL SELECT 'impossible date', 'conditions', 'STOP before START',
       COUNT(*) FROM stg_conditions WHERE STOP < START
UNION ALL SELECT 'impossible date', 'medications', 'STOP before START',
       COUNT(*) FROM stg_medications WHERE STOP < START

-- ---------- Missing critical fields ----------------------------------
UNION ALL SELECT 'missing field', 'patients', 'BIRTHDATE or GENDER null',
       COUNT(*) FROM stg_patients WHERE BIRTHDATE IS NULL OR GENDER IS NULL
UNION ALL SELECT 'missing field', 'encounters', 'PATIENT, START, CLASS or PAYER null',
       COUNT(*) FROM stg_encounters
       WHERE PATIENT IS NULL OR START IS NULL OR ENCOUNTERCLASS IS NULL OR PAYER IS NULL
UNION ALL SELECT 'missing field', 'encounters', 'STOP null (open encounter)',
       COUNT(*) FROM stg_encounters WHERE STOP IS NULL
UNION ALL SELECT 'missing field', 'observations', 'VALUE null',
       COUNT(*) FROM stg_observations WHERE VALUE IS NULL
UNION ALL SELECT 'missing field', 'observations', 'ENCOUNTER null (allowed; reported)',
       COUNT(*) FROM stg_observations WHERE ENCOUNTER IS NULL

-- ---------- Invalid values / domains ---------------------------------
UNION ALL SELECT 'invalid value', 'encounters', 'PAYER_COVERAGE > TOTAL_CLAIM_COST',
       COUNT(*) FROM stg_encounters
       WHERE CAST(PAYER_COVERAGE AS REAL) > CAST(TOTAL_CLAIM_COST AS REAL)
UNION ALL SELECT 'invalid value', 'observations', 'TYPE=numeric but VALUE not a number',
       COUNT(*) FROM stg_observations
       WHERE TYPE = 'numeric' AND (VALUE = '' OR VALUE GLOB '*[^0-9.eE+-]*')

-- ---------- Terminology ----------------------------------------------
UNION ALL SELECT 'terminology', 'observations', 'CODE not in LOINC format (SNOMED CT or Synthea-local)',
       COUNT(*) FROM stg_observations WHERE CODE NOT GLOB '[0-9]*-[0-9]'
UNION ALL SELECT 'terminology', 'observations', 'LOINC code with >1 description (codes)',
       COUNT(*) FROM (SELECT CODE FROM stg_observations GROUP BY CODE
                      HAVING COUNT(DISTINCT DESCRIPTION) > 1)
UNION ALL SELECT 'terminology', 'medications', 'RxNorm code with >1 description (codes)',
       COUNT(*) FROM (SELECT CODE FROM stg_medications GROUP BY CODE
                      HAVING COUNT(DISTINCT DESCRIPTION) > 1)
UNION ALL SELECT 'terminology', 'conditions+procedures+encounters',
       'SNOMED CT code with >1 description (codes)',
       COUNT(*) FROM (SELECT CODE FROM (
                          SELECT CODE, DESCRIPTION FROM stg_conditions
                          UNION SELECT CODE, DESCRIPTION FROM stg_procedures
                          UNION SELECT CODE, DESCRIPTION FROM stg_encounters)
                      GROUP BY CODE HAVING COUNT(*) > 1);
