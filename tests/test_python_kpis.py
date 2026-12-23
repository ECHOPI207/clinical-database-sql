"""Boundary tests for the pandas side of the cross-check.

These build their own tiny encounter table, so they run without the Synthea
download and pin the edges the definition turns on: a gap of exactly 30 days
counts, 31 does not, a patient who died on the discharge day is not an index
stay, and the window is judged on the index stay's start while the look-forward
may reach past it.
"""
import sys
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))

import python_kpis  # noqa: E402


def encounters(rows):
    return pd.DataFrame(
        [{"PATIENT": p, "START": s, "STOP": e, "ENCOUNTERCLASS": c} for p, s, e, c in rows])


def patients(rows):
    return pd.DataFrame([{"Id": i, "DEATHDATE": d} for i, d in rows])


def test_gap_of_exactly_30_days_counts_and_31_does_not():
    enc = encounters([
        ("p1", "2015-01-01T00:00:00Z", "2015-01-05T00:00:00Z", "inpatient"),
        ("p1", "2015-02-04T00:00:00Z", "2015-02-06T00:00:00Z", "inpatient"),
        ("p2", "2015-01-01T00:00:00Z", "2015-01-05T00:00:00Z", "inpatient"),
        ("p2", "2015-02-05T00:00:00Z", "2015-02-07T00:00:00Z", "inpatient"),
    ])
    out = python_kpis.count_from_frames(enc, patients([("p1", None), ("p2", None)]))
    assert out["index_stays"] == 4
    assert out["readmissions_30d"] == 1  # p1 at 30 days; p2 at 31 does not


def test_death_on_the_discharge_day_is_not_an_index_stay():
    enc = encounters([("p1", "2015-01-01T00:00:00Z", "2015-01-05T00:00:00Z", "inpatient")])
    alive = python_kpis.count_from_frames(enc, patients([("p1", None)]))
    died = python_kpis.count_from_frames(enc, patients([("p1", "2015-01-05")]))
    assert alive["index_stays"] == 1
    assert died["index_stays"] == 0


def test_non_inpatient_encounters_are_ignored():
    enc = encounters([
        ("p1", "2015-01-01T00:00:00Z", "2015-01-05T00:00:00Z", "inpatient"),
        ("p1", "2015-01-10T00:00:00Z", "2015-01-10T00:00:00Z", "emergency"),
        ("p1", "2015-03-01T00:00:00Z", "2015-03-02T00:00:00Z", "inpatient"),
    ])
    out = python_kpis.count_from_frames(enc, patients([("p1", None)]))
    assert out["index_stays"] == 2
    assert out["readmissions_30d"] == 0  # the emergency visit does not bridge the gap


def test_window_uses_the_index_start_and_looks_past_the_window():
    enc = encounters([
        ("p1", "2019-12-20T00:00:00Z", "2019-12-25T00:00:00Z", "inpatient"),
        ("p1", "2020-01-10T00:00:00Z", "2020-01-12T00:00:00Z", "inpatient"),
        ("p2", "2009-12-20T00:00:00Z", "2009-12-25T00:00:00Z", "inpatient"),
    ])
    out = python_kpis.count_from_frames(enc, patients([("p1", None), ("p2", None)]))
    assert out["index_stays"] == 1          # p1's 2019 stay; p2 starts before 2010
    assert out["readmissions_30d"] == 1     # followed up into 2020
