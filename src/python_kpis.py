"""A second, independent implementation of the readmission KPI, in pandas.

The point of the cross-check is that the same definition, written once in SQL
(sql/04_views.sql) and once here, lands on the same two numbers from the same
Synthea export. Keeping both in this repository means the check runs on a fresh
clone; it used to read a JSON file from a sibling repository on the author's
disk, so on any other machine it printed "skipped" and the committed result went
unchallenged.

What the check does show: the two implementations agree. What it does not show:
that the definition itself matches any official measure. It does not. The CMS
hospital-wide readmission measure excludes discharges against medical advice,
transfers to another acute-care hospital and planned readmissions, and covers
Medicare fee-for-service patients aged 65 and over. None of those exclusions is
applied here, and Synthea carries no planned-readmission marker.
"""

from __future__ import annotations

import pandas as pd

from config import RAW_DIR

READMISSION_DAYS = 30
SECONDS_PER_DAY = 86_400
WINDOW_START = pd.Timestamp("2010-01-01", tz="UTC")
WINDOW_END = pd.Timestamp("2020-01-01", tz="UTC")


def count_from_frames(encounters: pd.DataFrame, patients: pd.DataFrame) -> dict[str, int]:
    """Index stays and 30-day readmissions over the 2010-2019 window.

    An index stay is an inpatient encounter whose patient did not die on or
    before its discharge date. It counts as readmitted when the same patient's
    next inpatient encounter starts between 0 and 30 days after that discharge.

    Every inpatient encounter in the frame is used to look forward, including
    those after the window, so a stay discharged on 2019-12-31 still has a full
    30 days of follow-up. Only the index stay itself has to start in the window.

    Takes frames rather than paths so the boundaries can be tested without the
    Synthea download.
    """
    inpatient = encounters[encounters["ENCOUNTERCLASS"] == "inpatient"].copy()
    inpatient["start_ts"] = pd.to_datetime(inpatient["START"], utc=True)
    inpatient["stop_ts"] = pd.to_datetime(inpatient["STOP"], utc=True)
    inpatient = inpatient.sort_values(["PATIENT", "start_ts"])

    next_start = inpatient.groupby("PATIENT")["start_ts"].shift(-1)
    gap_days = (next_start - inpatient["stop_ts"]).dt.total_seconds() / SECONDS_PER_DAY

    death = inpatient["PATIENT"].map(patients.set_index("Id")["DEATHDATE"])
    died_in_stay = pd.to_datetime(death).dt.tz_localize("UTC") <= inpatient["stop_ts"].dt.floor("D")
    died_in_stay = died_in_stay.fillna(False)

    eligible = ~died_in_stay
    readmitted = eligible & gap_days.between(0, READMISSION_DAYS)

    in_window = inpatient["start_ts"].between(WINDOW_START, WINDOW_END, inclusive="left")
    return {"index_stays": int((eligible & in_window).sum()),
            "readmissions_30d": int((readmitted & in_window).sum())}


def readmission_counts() -> dict[str, int]:
    """Read the Synthea export and count index stays and 30-day readmissions."""
    encounters = pd.read_csv(RAW_DIR / "encounters.csv",
                             usecols=["PATIENT", "START", "STOP", "ENCOUNTERCLASS"])
    patients = pd.read_csv(RAW_DIR / "patients.csv", usecols=["Id", "DEATHDATE"])
    return count_from_frames(encounters, patients)


if __name__ == "__main__":
    print(readmission_counts())
