"""Tests for the clinical database build artifacts."""
import json, re
from pathlib import Path
import pandas as pd
import pytest

ROOT = Path(__file__).resolve().parents[1]

def test_cross_check_exact():
    """The SQL and pandas sides must agree, by value and not by substring.

    This used to search the serialised JSON for "1102" and "373", which passes
    whenever those digits appear anywhere in the file, including in view_rows,
    and never looked at the match flag.
    """
    cc = json.loads((ROOT / "reports/cross_check.json").read_text())
    assert cc["sql_index_stays"] == cc["python_index_stays"] == 1102
    assert cc["sql_readmissions_30d"] == cc["python_readmissions_30d"] == 373
    assert cc["match"] is True

def test_load_audit_ledger_balances():
    la = pd.read_csv(ROOT / "reports/load_audit.csv")
    # Every staged row is either loaded or rejected with the audit trail:
    # 442 exact-duplicate observations and 5 medications rejected at load.
    assert (la.rows_staged == la.rows_loaded + la.rows_rejected).all()
    assert la.rows_rejected.sum() == 447

def test_data_quality_findings_itemized():
    dq = pd.read_csv(ROOT / "reports/data_quality_checks.csv")
    # Structural checks (duplicate ids, referential integrity) must be clean;
    # content findings (Synthea quirks) are itemized, not hidden.
    structural = dq[dq.category.isin(["duplicate id", "referential integrity", "orphan"])]
    assert (structural.failing_rows == 0).all()
    findings = dq[dq.failing_rows > 0]
    assert len(findings) >= 5  # duplicates/dates/terminology findings are reported
    assert findings.detail.str.len().min() > 0  # every finding carries an explanation

def test_schema_strict_and_fk():
    sql = (ROOT / "sql/01_schema.sql").read_text()
    assert "STRICT" in sql.upper()
    assert "FOREIGN KEY" in sql.upper() or "REFERENCES" in sql.upper()

def test_concepts_keyed_by_system_and_code():
    sql = (ROOT / "sql/01_schema.sql").read_text()
    assert re.search(r"PRIMARY KEY\s*\(\s*code_system\s*,\s*code\s*\)", sql, re.I)

def test_all_15_query_results_exist():
    for i in range(1, 16):
        assert (ROOT / f"reports/query_results/Q{i:02d}.csv").exists()

def test_q01_census_total():
    q1 = pd.read_csv(ROOT / "reports/query_results/Q01.csv")
    assert q1.total.sum() == 1000  # living patients at reference date

def test_q04_readmission_years():
    q4 = pd.read_csv(ROOT / "reports/query_results/Q04.csv")
    assert q4.readmissions_30d.sum() > 0
    assert q4.readmission_rate_pct.between(0, 100).all()

def test_views_defined():
    sql = "".join(p.read_text() for p in (ROOT / "sql").glob("*.sql"))
    for v in ["vw_encounter_facts", "vw_inpatient_stays", "vw_patient_summary"]:
        assert v in sql

def test_no_icd_claimed():
    sql = (ROOT / "sql/01_schema.sql").read_text().lower()
    assert "never icd" in sql  # explicit design statement
    assert "create table icd" not in sql
