"""Download the Synthea(TM) synthetic-patient CSV sample (April 2020 release).

Source : https://github.com/synthetichealth/synthea-sample-data
File   : downloads/synthea_sample_data_csv_apr2020.zip (~9 MB)
Terms  : Synthea software is Apache-2.0; the sample-data repository carries no
         separate license file. All records are fully synthetic (no real patients).
A fixed, versioned file is used (not "latest") so results stay reproducible.
"""

from __future__ import annotations

import hashlib
import io
import urllib.request
import zipfile
from pathlib import Path

DATA_URL = ("https://synthetichealth.github.io/synthea-sample-data/downloads/"
            "synthea_sample_data_csv_apr2020.zip")
RAW_DIR = Path(__file__).resolve().parents[1] / "data" / "raw"
NEEDED = ("patients.csv", "encounters.csv", "organizations.csv", "payers.csv",
          "conditions.csv", "providers.csv", "observations.csv", "medications.csv",
          "procedures.csv")  # the last four are reused by Project 3
TIMEOUT_SECONDS = 120


def main() -> None:
    """Download once, extract the needed CSVs flat into data/raw, print checksums."""
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    if not all((RAW_DIR / f).exists() for f in NEEDED):
        print(f"Downloading {DATA_URL}")
        with urllib.request.urlopen(DATA_URL, timeout=TIMEOUT_SECONDS) as resp:
            archive = resp.read()
        with zipfile.ZipFile(io.BytesIO(archive)) as zf:
            for member in zf.namelist():
                if Path(member).name in NEEDED:
                    (RAW_DIR / Path(member).name).write_bytes(zf.read(member))
    for name in NEEDED:
        path = RAW_DIR / name
        if not path.exists():
            raise FileNotFoundError(f"{name} missing from archive")
        digest = hashlib.sha256(path.read_bytes()).hexdigest()[:16]
        print(f"{name:20s} {path.stat().st_size:>12,} bytes  sha256[:16]={digest}")


if __name__ == "__main__":
    main()
