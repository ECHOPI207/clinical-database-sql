-- =====================================================================
-- 01_schema.sql : normalized EHR-style schema (SQLite 3.37+, STRICT tables)
-- Data: Synthea(TM) synthetic sample, April 2020 (no real patients).
-- Timestamps are stored as UTC text 'YYYY-MM-DD HH:MM:SS' (ISO-8601), so
-- lexical comparison equals chronological comparison.
-- Code systems are stored explicitly: SNOMED CT, LOINC, RxNorm (never ICD).
-- 'Synthea-local' marks Synthea's internal non-standard codes (DALY, QALY, QOLS).
-- =====================================================================
PRAGMA foreign_keys = ON;

-- ---------- Reference data -------------------------------------------
CREATE TABLE organizations (
    organization_id TEXT PRIMARY KEY,
    name            TEXT NOT NULL,
    city            TEXT,
    state           TEXT,
    zip             TEXT
) STRICT;

CREATE TABLE providers (
    provider_id     TEXT PRIMARY KEY,
    organization_id TEXT NOT NULL REFERENCES organizations (organization_id),
    name            TEXT NOT NULL,
    gender          TEXT CHECK (gender IN ('M', 'F')),
    specialty       TEXT
) STRICT;

CREATE TABLE payers (
    payer_id   TEXT PRIMARY KEY,
    name       TEXT NOT NULL UNIQUE,
    payer_type TEXT NOT NULL CHECK (payer_type IN ('Public', 'Private', 'Uninsured'))
) STRICT;

-- One row per clinical concept. Descriptions depend only on (code_system, code),
-- so they live here instead of being repeated in every fact row (3NF).
CREATE TABLE concepts (
    code_system TEXT NOT NULL CHECK (code_system IN ('SNOMED CT', 'LOINC', 'RxNorm', 'Synthea-local')),
    code        TEXT NOT NULL,
    description TEXT NOT NULL,
    PRIMARY KEY (code_system, code)
) STRICT;

-- ---------- Patients --------------------------------------------------
-- Data minimisation: SSN, driver's licence, passport and street address are
-- not loaded (synthetic, but the habit matters).
CREATE TABLE patients (
    patient_id  TEXT PRIMARY KEY,
    birth_date  TEXT NOT NULL,
    death_date  TEXT,
    first_name  TEXT,
    last_name   TEXT,
    gender      TEXT NOT NULL CHECK (gender IN ('M', 'F')),
    race        TEXT,
    ethnicity   TEXT,
    county      TEXT,
    state       TEXT,
    zip         TEXT,
    CHECK (death_date IS NULL OR death_date >= birth_date)
) STRICT;

-- ---------- Encounters ------------------------------------------------
CREATE TABLE encounters (
    encounter_id     TEXT PRIMARY KEY,
    patient_id       TEXT NOT NULL REFERENCES patients (patient_id),
    organization_id  TEXT NOT NULL REFERENCES organizations (organization_id),
    provider_id      TEXT NOT NULL REFERENCES providers (provider_id),
    payer_id         TEXT NOT NULL REFERENCES payers (payer_id),
    encounter_class  TEXT NOT NULL CHECK (encounter_class IN
        ('wellness', 'ambulatory', 'outpatient', 'urgentcare', 'emergency', 'inpatient')),
    start_ts         TEXT NOT NULL,
    stop_ts          TEXT,
    code_system      TEXT NOT NULL DEFAULT 'SNOMED CT' CHECK (code_system = 'SNOMED CT'),
    code             TEXT NOT NULL,
    reason_code      TEXT,                       -- SNOMED CT
    total_claim_cost REAL NOT NULL CHECK (total_claim_cost >= 0),
    payer_coverage   REAL NOT NULL CHECK (payer_coverage >= 0 AND payer_coverage <= total_claim_cost),
    CHECK (stop_ts IS NULL OR stop_ts >= start_ts),
    FOREIGN KEY (code_system, code) REFERENCES concepts (code_system, code),
    FOREIGN KEY (code_system, reason_code) REFERENCES concepts (code_system, code)
) STRICT;

-- ---------- Clinical facts -------------------------------------------
CREATE TABLE conditions (
    condition_id INTEGER PRIMARY KEY,
    patient_id   TEXT NOT NULL REFERENCES patients (patient_id),
    encounter_id TEXT NOT NULL REFERENCES encounters (encounter_id),
    code_system  TEXT NOT NULL DEFAULT 'SNOMED CT' CHECK (code_system = 'SNOMED CT'),
    code         TEXT NOT NULL,
    start_date   TEXT NOT NULL,
    stop_date    TEXT,
    CHECK (stop_date IS NULL OR stop_date >= start_date),
    FOREIGN KEY (code_system, code) REFERENCES concepts (code_system, code)
) STRICT;

CREATE TABLE observations (
    observation_id INTEGER PRIMARY KEY,
    patient_id     TEXT NOT NULL REFERENCES patients (patient_id),
    encounter_id   TEXT REFERENCES encounters (encounter_id),   -- nullable in source
    effective_ts   TEXT NOT NULL,
    -- Mostly LOINC; a few source rows carry SNOMED CT or Synthea-local codes,
    -- which are labelled as such rather than relabelled as LOINC.
    code_system    TEXT NOT NULL CHECK (code_system IN ('LOINC', 'SNOMED CT', 'Synthea-local')),
    code           TEXT NOT NULL,
    value_type     TEXT NOT NULL CHECK (value_type IN ('numeric', 'text')),
    value_num      REAL,
    value_text     TEXT,
    units          TEXT,                                          -- UCUM
    CHECK ((value_type = 'numeric' AND value_num IS NOT NULL)
        OR (value_type = 'text' AND value_text IS NOT NULL)),
    FOREIGN KEY (code_system, code) REFERENCES concepts (code_system, code)
) STRICT;

CREATE TABLE medications (
    medication_id  INTEGER PRIMARY KEY,
    patient_id     TEXT NOT NULL REFERENCES patients (patient_id),
    encounter_id   TEXT NOT NULL REFERENCES encounters (encounter_id),
    payer_id       TEXT NOT NULL REFERENCES payers (payer_id),
    code_system    TEXT NOT NULL DEFAULT 'RxNorm' CHECK (code_system = 'RxNorm'),
    code           TEXT NOT NULL,
    start_ts       TEXT NOT NULL,
    stop_ts        TEXT,                                          -- NULL = still active
    reason_code    TEXT,                                          -- SNOMED CT
    base_cost      REAL NOT NULL CHECK (base_cost >= 0),
    payer_coverage REAL NOT NULL CHECK (payer_coverage >= 0),
    dispenses      INTEGER NOT NULL CHECK (dispenses >= 0),
    total_cost     REAL NOT NULL CHECK (total_cost >= 0),
    CHECK (stop_ts IS NULL OR stop_ts >= start_ts),
    FOREIGN KEY (code_system, code) REFERENCES concepts (code_system, code)
) STRICT;

CREATE TABLE procedures (
    procedure_id INTEGER PRIMARY KEY,
    patient_id   TEXT NOT NULL REFERENCES patients (patient_id),
    encounter_id TEXT NOT NULL REFERENCES encounters (encounter_id),
    performed_ts TEXT NOT NULL,
    code_system  TEXT NOT NULL DEFAULT 'SNOMED CT' CHECK (code_system = 'SNOMED CT'),
    code         TEXT NOT NULL,
    reason_code  TEXT,                                            -- SNOMED CT
    base_cost    REAL NOT NULL CHECK (base_cost >= 0),
    FOREIGN KEY (code_system, code) REFERENCES concepts (code_system, code)
) STRICT;

-- ---------- ETL audit -------------------------------------------------
CREATE TABLE load_audit (
    table_name  TEXT PRIMARY KEY,
    rows_staged INTEGER NOT NULL,
    rows_loaded INTEGER NOT NULL,
    rows_rejected INTEGER GENERATED ALWAYS AS (rows_staged - rows_loaded) VIRTUAL
) STRICT;
