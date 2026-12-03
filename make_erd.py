"""Generate an ERD image from sql/01_schema.sql (tables, keys, foreign keys)."""
import re
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch

ROOT = Path(__file__).parent
sql = (ROOT / "sql/01_schema.sql").read_text()

tables = {}
for m in re.finditer(r"CREATE TABLE (\w+) \((.*?)\n\)\s*(STRICT)?;", sql, re.S):
    name, body = m.group(1), m.group(2)
    cols, fks = [], []
    for line in body.splitlines():
        line = line.strip().rstrip(",")
        if not line or line.startswith("--"):
            continue
        cm = re.match(r"(\w+)\s+(\w+(?:\([^)]*\))?)", line)
        if cm and cm.group(1).upper() not in ("PRIMARY", "FOREIGN", "UNIQUE", "CHECK", "CONSTRAINT"):
            cols.append((cm.group(1), cm.group(2)))
        fm = re.search(r"REFERENCES (\w+)\s*\((\w+)\)", line)
        if fm and cm and cm.group(1).upper() not in ("PRIMARY", "FOREIGN"):
            fks.append((cm.group(1), fm.group(1), fm.group(2)))
        if cm and "PRIMARY KEY" in line.upper():
            tables.setdefault(name, {}).setdefault("pk", []).append(cm.group(1))
        pm = re.search(r"PRIMARY KEY\s*\(([^)]*)\)", line)
        if pm and line.upper().startswith("PRIMARY"):
            tables.setdefault(name, {})["pk"] = [c.strip() for c in pm.group(1).split(",")]
        fk2 = re.search(r"FOREIGN KEY\s*\((\w+)\)\s*REFERENCES (\w+)\s*\((\w+)\)", line)
        if fk2:
            fks.append((fk2.group(1), fk2.group(2), fk2.group(3)))
    tables.setdefault(name, {})["cols"] = cols
    tables[name]["fks"] = fks
    tables[name].setdefault("pk", [])

pos = {
    "organizations": (0.02, 0.72), "providers": (0.02, 0.44), "payers": (0.02, 0.18),
    "patients": (0.30, 0.66), "concepts": (0.30, 0.16),
    "encounters": (0.56, 0.60), "conditions": (0.82, 0.78), "observations": (0.82, 0.50),
    "medications": (0.82, 0.24), "procedures": (0.56, 0.14), "load_audit": (0.30, 0.86),
}
W, H = 0.20, 0.16
fig, ax = plt.subplots(figsize=(15, 9))
ax.set_xlim(0, 1.06); ax.set_ylim(0, 1); ax.axis("off")
ax.set_title("Clinical database schema — Project 04 (generated from sql/01_schema.sql)",
             fontsize=14, fontweight="bold", color="#171233", loc="left")
centers = {}
for name, (x, y) in pos.items():
    t = tables[name]
    box = FancyBboxPatch((x, y), W, H, boxstyle="round,pad=0.006,rounding_size=0.012",
                         fc="white", ec="#5e17eb", lw=1.4)
    ax.add_patch(box)
    ax.text(x + 0.008, y + H - 0.022, name, fontsize=9.5, fontweight="bold", color="#5e17eb", va="top")
    lines = []
    for c, typ in t["cols"][:7]:
        mark = "PK " if c in t["pk"] else ("FK " if any(f[0] == c for f in t["fks"]) else "   ")
        lines.append(f"{mark}{c} : {typ}")
    if len(t["cols"]) > 7:
        lines.append(f"   … +{len(t['cols']) - 7} more")
    ax.text(x + 0.008, y + H - 0.045, "\n".join(lines), fontsize=6.8, color="#26223a", va="top", family="monospace")
    centers[name] = (x + W / 2, y + H / 2)
for name, t in tables.items():
    for col, ref, _ in t["fks"]:
        if ref in centers and name in centers:
            x1, y1 = centers[name]; x2, y2 = centers[ref]
            ax.annotate("", xy=(x2, y2), xytext=(x1, y1),
                        arrowprops=dict(arrowstyle="->", color="#0e7c86", lw=1.3,
                                        connectionstyle="arc3,rad=0.15", shrinkA=30, shrinkB=30))
ax.text(0.02, 0.015, "Arrows: foreign key → referenced table · PK = primary key · FK = foreign key · concepts keyed by (code_system, code): SNOMED CT / LOINC / RxNorm",
        fontsize=8, color="#5a5570")
out = ROOT / "figures" / "erd.png"
out.parent.mkdir(exist_ok=True)
fig.tight_layout(); fig.savefig(out, dpi=200, bbox_inches="tight")
print("ERD written:", out)
