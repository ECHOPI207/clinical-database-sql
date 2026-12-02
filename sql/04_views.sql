-- =====================================================================
-- 04_views.sql : reporting views (a stable interface for BI tools such as
-- the Project 2 dashboard). Reference date for ages: last encounter in DB.
-- =====================================================================

-- One row per encounter with labelled dimensions and LOS in days.
CREATE VIEW vw_encounter_facts AS
SELECT e.encounter_id,
       e.patient_id,
       e.encounter_class,
       e.start_ts,
       e.stop_ts,
       CAST(strftime('%Y', e.start_ts) AS INTEGER)               AS year,
       strftime('%Y-%m', e.start_ts)                             AS year_month,
       ROUND(julianday(e.stop_ts) - julianday(e.start_ts), 3)    AS los_days,
       c.description                                             AS encounter_type,
       o.name                                                    AS organization_name,
       py.name                                                   AS payer_name,
       py.payer_type,
       e.total_claim_cost,
       e.payer_coverage,
       e.total_claim_cost - e.payer_coverage                     AS patient_cost
FROM encounters AS e
JOIN concepts      AS c  ON c.code_system = e.code_system AND c.code = e.code
JOIN organizations AS o  ON o.organization_id = e.organization_id
JOIN payers        AS py ON py.payer_id = e.payer_id;

-- One row per inpatient stay with the next inpatient admission of the same
-- patient and a 30-day readmission flag (stay must not end in death).
CREATE VIEW vw_inpatient_stays AS
WITH stays AS (
    SELECT e.encounter_id, e.patient_id, e.start_ts, e.stop_ts, e.payer_id,
           LEAD(e.start_ts) OVER (PARTITION BY e.patient_id ORDER BY e.start_ts) AS next_start_ts
    FROM encounters AS e
    WHERE e.encounter_class = 'inpatient'
)
SELECT s.encounter_id,
       s.patient_id,
       s.start_ts,
       s.stop_ts,
       ROUND(julianday(s.stop_ts) - julianday(s.start_ts), 3)            AS los_days,
       s.next_start_ts,
       ROUND(julianday(s.next_start_ts) - julianday(s.stop_ts), 2)      AS days_to_next_admission,
       CASE WHEN p.death_date IS NOT NULL AND p.death_date <= date(s.stop_ts)
            THEN 0 ELSE 1 END                                            AS readmit_eligible,
       CASE WHEN (p.death_date IS NULL OR p.death_date > date(s.stop_ts))
             AND julianday(s.next_start_ts) - julianday(s.stop_ts) BETWEEN 0 AND 30
            THEN 1 ELSE 0 END                                            AS readmit_30d
FROM stays AS s
JOIN patients AS p ON p.patient_id = s.patient_id;

-- One row per patient: demographics, utilisation and latest HbA1c.
CREATE VIEW vw_patient_summary AS
WITH ref AS (SELECT MAX(start_ts) AS ts FROM encounters),
enc AS (
    SELECT patient_id,
           COUNT(*)                                            AS encounters,
           SUM(encounter_class = 'inpatient')                  AS inpatient_stays,
           SUM(encounter_class = 'emergency')                  AS emergency_visits,
           MIN(start_ts)                                       AS first_encounter,
           MAX(start_ts)                                       AS last_encounter
    FROM encounters GROUP BY patient_id
),
active_conditions AS (
    SELECT patient_id, COUNT(DISTINCT code) AS active_conditions
    FROM conditions WHERE stop_date IS NULL GROUP BY patient_id
),
active_meds AS (
    SELECT patient_id, COUNT(DISTINCT code) AS active_medications
    FROM medications WHERE stop_ts IS NULL GROUP BY patient_id
),
hba1c AS (
    SELECT patient_id, value_num, effective_ts,
           ROW_NUMBER() OVER (PARTITION BY patient_id ORDER BY effective_ts DESC) AS rn
    FROM observations WHERE code_system = 'LOINC' AND code = '4548-4'
)
SELECT p.patient_id,
       p.gender,
       p.race,
       p.ethnicity,
       p.birth_date,
       p.death_date,
       CAST((julianday(COALESCE(p.death_date, date(ref.ts))) - julianday(p.birth_date)) / 365.25
            AS INTEGER)                                   AS age_years,
       COALESCE(enc.encounters, 0)                        AS encounters,
       COALESCE(enc.inpatient_stays, 0)                   AS inpatient_stays,
       COALESCE(enc.emergency_visits, 0)                  AS emergency_visits,
       enc.first_encounter,
       enc.last_encounter,
       COALESCE(ac.active_conditions, 0)                  AS active_conditions,
       COALESCE(am.active_medications, 0)                 AS active_medications,
       COALESCE(am.active_medications, 0) >= 5            AS polypharmacy_flag,
       h.value_num                                        AS latest_hba1c_pct,
       h.effective_ts                                     AS latest_hba1c_ts
FROM patients AS p
CROSS JOIN ref
LEFT JOIN enc                    ON enc.patient_id = p.patient_id
LEFT JOIN active_conditions AS ac ON ac.patient_id = p.patient_id
LEFT JOIN active_meds       AS am ON am.patient_id = p.patient_id
LEFT JOIN hba1c             AS h  ON h.patient_id = p.patient_id AND h.rn = 1;
