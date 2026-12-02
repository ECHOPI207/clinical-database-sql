# Data

The database is built from a Synthea CSV export (patients, encounters,
conditions, observations, medications, procedures, organizations, payers,
providers). Synthea sample exports are published by the Synthea project:
https://synthetichealth.github.io/synthea/ — place the CSV files in
`data/raw/`, then run `python src/build_db.py`.

The built database (`data/processed/clinical.db`, ~124 MB) is not committed;
it is regenerated deterministically by the build script.
