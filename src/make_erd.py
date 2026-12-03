"""Draw the entity-relationship diagram straight from sql/01_schema.sql.

Every table, column, primary key and foreign key comes from SQLite itself
(PRAGMA table_xinfo / foreign_key_list), so the figure cannot drift from the DDL.
Row counts come from data/processed/clinical.db when it exists, otherwise
from reports/load_audit.csv.

Needs the Graphviz `dot` program on PATH (apt install graphviz / brew install graphviz).

Usage (from the project folder):  python src/make_erd.py
Writes: reports/figures/schema_erd.png and reports/figures/schema_erd.svg
"""

from __future__ import annotations

import csv
import shutil
import sqlite3
import subprocess

from config import DB_PATH, REPORTS_DIR, SQL_DIR

OUT_DIR = REPORTS_DIR / "figures"

# Colours match the portfolio and case-study palette.
INK, MUTED, NULL_GREY = "#1b1340", "#6b6390", "#9a93b8"
PK_GOLD, FK_TEAL = "#c98a12", "#0f9d8a"
HEADER = {"ref": "#6d5bd0", "core": "#5e17eb", "fact": "#0f9d8a", "term": "#c98a12", "etl": "#7a7a8c"}
GROUP = {"organizations": "ref", "providers": "ref", "payers": "ref", "patients": "core",
         "encounters": "core", "conditions": "fact", "observations": "fact", "medications": "fact",
         "procedures": "fact", "concepts": "term", "load_audit": "etl"}
EDGE = {"concepts": "#c98a12", "patients": "#8b5cf6", "encounters": "#8b5cf6"}


def read_schema() -> tuple[list[str], dict, dict]:
    """Execute the DDL in memory and read tables, columns and foreign keys back."""
    con = sqlite3.connect(":memory:")
    con.executescript((SQL_DIR / "01_schema.sql").read_text())
    tables = [r[0] for r in con.execute(
        "SELECT name FROM sqlite_master WHERE type='table' ORDER BY rowid")]
    columns, fks = {}, {}
    for t in tables:
        # name, type, notnull, pk, hidden (hidden>0 = generated column)
        columns[t] = [(c[1], c[2], c[3], c[5], c[6])
                      for c in con.execute(f"PRAGMA table_xinfo({t})")]
        groups: dict[int, list] = {}
        for fk_id, _seq, ref, frm, to, *_ in con.execute(f"PRAGMA foreign_key_list({t})"):
            groups.setdefault(fk_id, [ref, [], []])
            groups[fk_id][1].append(frm)
            groups[fk_id][2].append(to)
        fks[t] = list(groups.values())
    con.close()
    return tables, columns, fks


def read_row_counts(tables: list[str]) -> dict[str, int]:
    """Prefer live counts from the built database; fall back to the load audit."""
    if DB_PATH.exists():
        con = sqlite3.connect(DB_PATH)
        counts = {t: con.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0]
                  for t in tables if t != "load_audit"}
        con.close()
        return counts
    audit = REPORTS_DIR / "load_audit.csv"
    if audit.exists():
        with audit.open() as fh:
            return {r["table_name"]: int(r["rows_loaded"]) for r in csv.DictReader(fh)}
    return {}


def node_label(table: str, columns: list, fk_cols: set, rows: dict) -> str:
    colour = HEADER[GROUP.get(table, "ref")]
    if table in rows:
        sub = f"{rows[table]:,} rows"
    elif table == "concepts":
        sub = "lookup · PK (code_system, code)"
    else:
        sub = "ETL audit"
    parts = [f'<TABLE BORDER="0" CELLBORDER="0" CELLSPACING="0" CELLPADDING="3" BGCOLOR="white">',
             f'<TR><TD BGCOLOR="{colour}" ALIGN="LEFT" COLSPAN="3">'
             f'<FONT COLOR="white" POINT-SIZE="13"><B>{table}</B></FONT>'
             f'<FONT COLOR="#ece8ff" POINT-SIZE="9">   {sub}</FONT></TD></TR>']
    for name, typ, notnull, pk, hidden in columns:
        tag = " ".join(x for x in ("PK" if pk else "", "FK" if name in fk_cols else "") if x)
        tag_cell = (f'<FONT POINT-SIZE="9" COLOR="{PK_GOLD if pk else FK_TEAL}"><B>{tag}</B></FONT>'
                    if tag else " ")
        null_mark = "" if (notnull or pk or hidden) else \
            f'<FONT COLOR="{NULL_GREY}" POINT-SIZE="8"> null</FONT>'
        type_text = "generated" if hidden else typ.lower()
        parts.append(f'<TR><TD ALIGN="LEFT" PORT="{name}">{tag_cell}</TD>'
                     f'<TD ALIGN="LEFT"><FONT POINT-SIZE="10" COLOR="{INK}">{name}</FONT>{null_mark}</TD>'
                     f'<TD ALIGN="RIGHT" PORT="{name}_r"><FONT POINT-SIZE="8" COLOR="{MUTED}">{type_text}</FONT></TD></TR>')
    parts.append("</TABLE>")
    return "<" + "".join(parts) + ">"


def build_dot(tables: list[str], columns: dict, fks: dict, rows: dict) -> str:
    out = [
        "digraph ERD {",
        'graph [rankdir=LR, bgcolor="white", nodesep=0.45, ranksep=1.0, pad=0.4, '
        'fontname="Helvetica", splines=true, newrank=true, labelloc=t, '
        f'label=<<FONT POINT-SIZE="18" COLOR="{INK}"><B>Clinical database schema</B></FONT><BR/>'
        f'<FONT POINT-SIZE="11" COLOR="{MUTED}">Generated from sql/01_schema.sql · '
        "crow's foot = many · dashed = nullable FK · Synthea synthetic data</FONT>>];",
        'node [shape=plain, fontname="Helvetica"];',
        f'edge [fontname="Helvetica", fontsize=9, fontcolor="{MUTED}", penwidth=1.3, arrowsize=0.8];',
    ]
    for t in tables:
        fk_cols = {c for _ref, frm, _to in fks[t] for c in frm}
        out.append(f'"{t}" [label={node_label(t, columns[t], fk_cols, rows)}];')
    out += ["{rank=same; conditions; observations; procedures; medications}",
            "{rank=same; concepts; load_audit}",
            "concepts -> load_audit [style=invis];"]
    for t in tables:
        info = {c[0]: c for c in columns[t]}
        for ref, frm, to in fks[t]:
            nullable = any(not info[c][2] and not info[c][3] for c in frm)
            colour = EDGE.get(ref, "#6d5bd0")
            style = ", style=dashed" if nullable else ""
            label = f', label="{", ".join(frm)}"' if len(frm) > 1 else ""
            if ref == "concepts":
                # child on the left, lookup on the far right
                out.append(f'"{t}":"{frm[-1]}_r":e -> "concepts":"{to[-1]}":w '
                           f'[dir=both, arrowtail=crow, arrowhead=teetee, color="{colour}"{style}{label}];')
            else:
                out.append(f'"{ref}":"{to[0]}_r":e -> "{t}":"{frm[0]}":w '
                           f'[dir=both, arrowtail=teetee, arrowhead=crow, color="{colour}"{style}{label}];')
    out.append("}")
    return "\n".join(out)


def main() -> None:
    if shutil.which("dot") is None:
        raise SystemExit("Graphviz 'dot' not found: install graphviz first.")
    tables, columns, fks = read_schema()
    rows = read_row_counts(tables)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    dot_src = build_dot(tables, columns, fks, rows)
    (OUT_DIR / "schema_erd.dot").write_text(dot_src)
    for fmt, extra in (("png", ["-Gdpi=180"]), ("svg", [])):
        subprocess.run(["dot", f"-T{fmt}", *extra, "-o", str(OUT_DIR / f"schema_erd.{fmt}")],
                       input=dot_src, text=True, check=True)
    n_fk = sum(len(v) for v in fks.values())
    print(f"ERD written to {OUT_DIR}: {len(tables)} tables, {n_fk} foreign keys")


if __name__ == "__main__":
    main()
