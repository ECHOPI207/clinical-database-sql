import sqlite3
import pathlib

DDL = pathlib.Path(__file__).resolve().parents[1] / "sql" / "01_schema.sql"


def _con():
    c = sqlite3.connect(":memory:")
    c.executescript(DDL.read_text())
    return c


def test_table_and_fk_counts():
    c = _con()
    tables = [r[0] for r in c.execute("select name from sqlite_master where type='table'")]
    fks = sum(len({r[0] for r in c.execute(f"pragma foreign_key_list({t})")}) for t in tables)
    assert len(tables) == 11 and fks == 20
