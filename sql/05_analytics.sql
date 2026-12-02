-- =====================================================================
-- 05_analytics.sql : 15 analytical queries on the clinical database.
-- Each block starts with "-- QNN | <business question>" so that
-- src/run_analytics.py can run them one by one and save the results.
-- Reference date for "current" status = last encounter start in the DB.
-- Synthetic data (Synthea); not for clinical use.
-- =====================================================================

-- Q01 | Who are our living patients? Census by age band and gender (as of the reference date).
WITH ref AS (SELECT date(MAX(start_ts)) AS d FROM encounters),
ages AS (
    SELECT p.gender,
           CAST((julianday(ref.d) - julianday(p.birth_date)) / 365.25 AS INTEGER) AS age
    FROM patients AS p CROSS JOIN ref
    WHERE p.death_date IS NULL
)
SELECT CASE WHEN age < 18 THEN '0-17' WHEN age < 35 THEN '18-34' WHEN age < 50 THEN '35-49'
            WHEN age < 65 THEN '50-64' WHEN age < 80 THEN '65-79' ELSE '80+' END AS age_band,
       SUM(gender = 'F') AS female,
       SUM(gender = 'M') AS male,
       COUNT(*)          AS total
FROM ages
GROUP BY age_band
ORDER BY age_band;

-- Q02 | How is encounter volume split across care settings each year (2015-2019), and what share does each class take?
SELECT CAST(strftime('%Y', start_ts) AS INTEGER) AS year,
       encounter_class,
       COUNT(*) AS encounters,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY strftime('%Y', start_ts)), 1)
           AS pct_of_year
FROM encounters
WHERE start_ts >= '2015-01-01' AND start_ts < '2020-01-01'
GROUP BY year, encounter_class
ORDER BY year, encounters DESC;

-- Q03 | What is the average length of stay (days) by encounter class, and how many encounters have implausibly long durations (> 30 days)?
SELECT encounter_class,
       COUNT(*)                                                         AS encounters,
       ROUND(AVG(julianday(stop_ts) - julianday(start_ts)), 3)          AS avg_los_days,
       ROUND(AVG(CASE WHEN julianday(stop_ts) - julianday(start_ts) <= 30
                      THEN julianday(stop_ts) - julianday(start_ts) END), 3) AS avg_los_days_le_30,
       SUM(julianday(stop_ts) - julianday(start_ts) > 30)               AS encounters_over_30_days,
       ROUND(MIN(julianday(stop_ts) - julianday(start_ts)), 3)          AS min_los_days,
       ROUND(MAX(julianday(stop_ts) - julianday(start_ts)), 2)          AS max_los_days
FROM encounters
WHERE start_ts >= '2010-01-01' AND start_ts < '2020-01-01'
GROUP BY encounter_class
ORDER BY avg_los_days DESC;

-- Q04 | What is the 30-day inpatient readmission rate per year? (LAG = previous discharge of the same patient)
WITH ip AS (
    SELECT e.patient_id, e.start_ts, e.stop_ts,
           LAG(e.stop_ts) OVER (PARTITION BY e.patient_id ORDER BY e.start_ts) AS prev_stop_ts
    FROM encounters AS e
    WHERE e.encounter_class = 'inpatient'
),
flagged AS (
    SELECT CAST(strftime('%Y', prev_stop_ts) AS INTEGER) AS index_year,
           julianday(start_ts) - julianday(prev_stop_ts) AS gap_days
    FROM ip
    WHERE prev_stop_ts IS NOT NULL
),
index_stays AS (       -- denominator: discharges per year (deaths during stay excluded)
    SELECT CAST(strftime('%Y', e.stop_ts) AS INTEGER) AS index_year, COUNT(*) AS discharges
    FROM encounters AS e JOIN patients AS p ON p.patient_id = e.patient_id
    WHERE e.encounter_class = 'inpatient'
      AND (p.death_date IS NULL OR p.death_date > date(e.stop_ts))
    GROUP BY index_year
)
SELECT s.index_year,
       s.discharges,
       COALESCE(SUM(f.gap_days BETWEEN 0 AND 30), 0)                       AS readmissions_30d,
       ROUND(100.0 * COALESCE(SUM(f.gap_days BETWEEN 0 AND 30), 0) / s.discharges, 1)
                                                                            AS readmission_rate_pct
FROM index_stays AS s
LEFT JOIN flagged AS f ON f.index_year = s.index_year
WHERE s.index_year BETWEEN 2010 AND 2019
GROUP BY s.index_year, s.discharges
ORDER BY s.index_year;

-- Q05 | Which three conditions (SNOMED CT) were diagnosed most often in each year? (RANK per year)
WITH yearly AS (
    SELECT CAST(strftime('%Y', c.start_date) AS INTEGER) AS year,
           c.code, k.description, COUNT(*) AS new_diagnoses
    FROM conditions AS c
    JOIN concepts AS k ON k.code_system = c.code_system AND k.code = c.code
    WHERE c.start_date >= '2015-01-01' AND c.start_date < '2020-01-01'
    GROUP BY year, c.code, k.description
),
ranked AS (
    SELECT *, RANK() OVER (PARTITION BY year ORDER BY new_diagnoses DESC) AS rnk
    FROM yearly
)
SELECT year, rnk, code AS snomed_ct_code, description, new_diagnoses
FROM ranked
WHERE rnk <= 3
ORDER BY year, rnk;

-- Q06 | Diabetic cohort (SNOMED CT 44054006) with HbA1c monitoring (LOINC 4548-4): who is tested and how recent/high is the latest value?
WITH ref AS (SELECT MAX(start_ts) AS ts FROM encounters),
cohort AS (
    SELECT DISTINCT c.patient_id
    FROM conditions AS c
    WHERE c.code_system = 'SNOMED CT' AND c.code = '44054006'
),
tests AS (
    SELECT o.patient_id, o.value_num, o.effective_ts,
           COUNT(*) OVER (PARTITION BY o.patient_id)                                     AS n_tests,
           ROW_NUMBER() OVER (PARTITION BY o.patient_id ORDER BY o.effective_ts DESC)    AS rn
    FROM observations AS o
    JOIN cohort USING (patient_id)
    WHERE o.code_system = 'LOINC' AND o.code = '4548-4'
)
SELECT p.patient_id,
       p.gender,
       CAST((julianday(COALESCE(p.death_date, date(ref.ts))) - julianday(p.birth_date)) / 365.25
            AS INTEGER)                                                   AS age,
       COALESCE(t.n_tests, 0)                                             AS hba1c_tests,
       t.value_num                                                        AS latest_hba1c_pct,
       date(t.effective_ts)                                               AS latest_test_date,
       CASE WHEN t.value_num IS NULL THEN 'never tested'
            WHEN t.value_num < 7 THEN '<7% (at target)'
            WHEN t.value_num <= 9 THEN '7-9% (above target)'
            ELSE '>9% (poor control)' END                                 AS control_band
FROM cohort
JOIN patients AS p USING (patient_id)
CROSS JOIN ref
LEFT JOIN tests AS t ON t.patient_id = cohort.patient_id AND t.rn = 1
ORDER BY latest_hba1c_pct DESC;

-- Q07 | How is glycaemic control distributed across the diabetic cohort (latest HbA1c band)?
WITH cohort AS (
    SELECT DISTINCT patient_id FROM conditions
    WHERE code_system = 'SNOMED CT' AND code = '44054006'
),
latest AS (
    SELECT o.patient_id, o.value_num,
           ROW_NUMBER() OVER (PARTITION BY o.patient_id ORDER BY o.effective_ts DESC) AS rn
    FROM observations AS o JOIN cohort USING (patient_id)
    WHERE o.code_system = 'LOINC' AND o.code = '4548-4'
)
SELECT CASE WHEN l.value_num IS NULL THEN 'never tested'
            WHEN l.value_num < 7 THEN '<7% (at target)'
            WHEN l.value_num <= 9 THEN '7-9% (above target)'
            ELSE '>9% (poor control)' END                      AS control_band,
       COUNT(*)                                                 AS patients,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)        AS pct_of_cohort
FROM cohort
LEFT JOIN latest AS l ON l.patient_id = cohort.patient_id AND l.rn = 1
GROUP BY control_band
ORDER BY patients DESC;

-- Q08 | How common is polypharmacy (>= 5 distinct active medications) among living patients?
WITH active AS (
    SELECT m.patient_id, COUNT(DISTINCT m.code) AS active_meds
    FROM medications AS m
    JOIN patients AS p ON p.patient_id = m.patient_id
    WHERE m.stop_ts IS NULL AND p.death_date IS NULL
    GROUP BY m.patient_id
),
living AS (SELECT COUNT(*) AS n FROM patients WHERE death_date IS NULL)
SELECT CASE WHEN active_meds >= 5 THEN '>=5 (polypharmacy)'
            WHEN active_meds >= 2 THEN '2-4' ELSE '1' END        AS active_medication_band,
       COUNT(*)                                                    AS patients,
       ROUND(100.0 * COUNT(*) / (SELECT n FROM living), 1)         AS pct_of_living_patients
FROM active
GROUP BY active_medication_band
HAVING COUNT(*) > 0
ORDER BY MIN(active_meds) DESC;

-- Q09 | Which medications (RxNorm) reach the most patients, and what do they cost in total?
SELECT m.code                                AS rxnorm_code,
       k.description,
       COUNT(DISTINCT m.patient_id)          AS patients,
       SUM(m.dispenses)                      AS dispenses,
       ROUND(SUM(m.total_cost), 0)           AS total_cost_usd,
       ROUND(100.0 * SUM(m.payer_coverage) / NULLIF(SUM(m.total_cost), 0), 1) AS payer_covered_pct
FROM medications AS m
JOIN concepts AS k ON k.code_system = m.code_system AND k.code = m.code
GROUP BY m.code, k.description
ORDER BY patients DESC, total_cost_usd DESC
LIMIT 10;

-- Q10 | Running total of encounters and claim cost through 2019 (monthly cumulative).
WITH monthly AS (
    SELECT strftime('%Y-%m', start_ts) AS month, COUNT(*) AS encounters,
           SUM(total_claim_cost) AS claim_cost
    FROM encounters
    WHERE start_ts >= '2019-01-01' AND start_ts < '2020-01-01'
    GROUP BY month
)
SELECT month,
       encounters,
       SUM(encounters) OVER (ORDER BY month ROWS UNBOUNDED PRECEDING)          AS cumulative_encounters,
       ROUND(SUM(claim_cost) OVER (ORDER BY month ROWS UNBOUNDED PRECEDING), 0) AS cumulative_claim_cost
FROM monthly
ORDER BY month;

-- Q11 | Payer mix and coverage rate by care setting (encounters x payers x concepts, 2010-2019).
SELECT e.encounter_class,
       py.payer_type,
       COUNT(*)                                                                AS encounters,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY e.encounter_class), 1)
                                                                               AS pct_of_class,
       ROUND(100.0 * SUM(e.payer_coverage) / SUM(e.total_claim_cost), 1)       AS coverage_rate_pct
FROM encounters AS e
JOIN payers   AS py ON py.payer_id = e.payer_id
JOIN concepts AS k  ON k.code_system = e.code_system AND k.code = e.code
WHERE e.start_ts >= '2010-01-01' AND e.start_ts < '2020-01-01'
GROUP BY e.encounter_class, py.payer_type
ORDER BY e.encounter_class, encounters DESC;

-- Q12 | Which organizations carry the largest workload (>= 500 encounters), and with how many providers and patients?
SELECT o.name                              AS organization,
       o.city,
       COUNT(*)                            AS encounters,
       COUNT(DISTINCT e.patient_id)        AS patients,
       COUNT(DISTINCT e.provider_id)       AS providers_seen,
       ROUND(1.0 * COUNT(*) / COUNT(DISTINCT e.provider_id), 1) AS encounters_per_provider
FROM encounters    AS e
JOIN organizations AS o  ON o.organization_id = e.organization_id
JOIN providers     AS pr ON pr.provider_id = e.provider_id
WHERE e.start_ts >= '2010-01-01' AND e.start_ts < '2020-01-01'
GROUP BY o.organization_id, o.name, o.city
HAVING COUNT(*) >= 500
ORDER BY encounters DESC;

-- Q13 | Hypertension cohort (SNOMED CT 59621000 essential hypertension): what share has latest systolic BP (LOINC 8480-6) >= 140 mmHg?
WITH cohort AS (
    SELECT DISTINCT patient_id FROM conditions
    WHERE code_system = 'SNOMED CT' AND code = '59621000'
),
latest_sbp AS (
    SELECT o.patient_id, o.value_num,
           ROW_NUMBER() OVER (PARTITION BY o.patient_id ORDER BY o.effective_ts DESC) AS rn
    FROM observations AS o JOIN cohort USING (patient_id)
    WHERE o.code_system = 'LOINC' AND o.code = '8480-6' AND o.units = 'mm[Hg]'
)
SELECT COUNT(*)                                                    AS hypertensive_patients,
       SUM(l.value_num IS NOT NULL)                                AS with_systolic_bp,
       SUM(l.value_num >= 140)                                     AS latest_sbp_ge_140,
       ROUND(100.0 * SUM(l.value_num >= 140) / SUM(l.value_num IS NOT NULL), 1) AS pct_uncontrolled,
       ROUND(AVG(l.value_num), 1)                                  AS mean_latest_sbp
FROM cohort
LEFT JOIN latest_sbp AS l ON l.patient_id = cohort.patient_id AND l.rn = 1;

-- Q14 | Frequent ED users (2010-2019): patients with >= 3 emergency visits in one calendar year, how they were paid for, and their active conditions.
WITH ed AS (
    SELECT e.patient_id,
           CAST(strftime('%Y', e.start_ts) AS INTEGER) AS year,
           COUNT(*)                                    AS ed_visits,
           SUM(py.payer_type = 'Public')               AS public_paid,
           SUM(py.payer_type = 'Private')              AS private_paid,
           SUM(py.payer_type = 'Uninsured')            AS uninsured
    FROM encounters AS e
    JOIN payers AS py ON py.payer_id = e.payer_id
    WHERE e.encounter_class = 'emergency'
      AND e.start_ts >= '2010-01-01' AND e.start_ts < '2020-01-01'
    GROUP BY e.patient_id, year
    HAVING COUNT(*) >= 3
),
active_conditions AS (
    SELECT patient_id, COUNT(DISTINCT code) AS n FROM conditions
    WHERE stop_date IS NULL GROUP BY patient_id
)
SELECT ed.year,
       ed.patient_id,
       p.gender,
       ed.ed_visits,
       ed.public_paid,
       ed.private_paid,
       ed.uninsured,
       COALESCE(ac.n, 0) AS active_conditions
FROM ed
JOIN patients AS p ON p.patient_id = ed.patient_id
LEFT JOIN active_conditions AS ac ON ac.patient_id = ed.patient_id
ORDER BY ed.ed_visits DESC, ed.year;

-- Q15 | Which procedures (SNOMED CT) are performed most during inpatient stays, and at what average cost?
SELECT pr.code                         AS snomed_ct_code,
       k.description,
       COUNT(*)                        AS procedures,
       COUNT(DISTINCT pr.patient_id)   AS patients,
       ROUND(AVG(pr.base_cost), 2)     AS avg_cost_usd
FROM procedures AS pr
JOIN encounters AS e ON e.encounter_id = pr.encounter_id
JOIN concepts   AS k ON k.code_system = pr.code_system AND k.code = pr.code
WHERE e.encounter_class = 'inpatient'
GROUP BY pr.code, k.description
ORDER BY procedures DESC
LIMIT 10;
