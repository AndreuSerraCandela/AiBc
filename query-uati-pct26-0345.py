"""Líneas UATI PCT26-0345 / 0346 (Balaguer)."""
from pathlib import Path

import pyodbc

ENV_PATH = Path(r"C:\Users\Andres\Source\Python\AgenteBc\db.local.env")
T_LINE = "UATI$Purchase Line$437dbf0e-84ff-417a-965d-ed2bb9650972"
T_HDR = "UATI$Purchase Header$437dbf0e-84ff-417a-965d-ed2bb9650972"


def load_env(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        s = line.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k, v = s.split("=", 1)
        out[k.strip()] = v.strip()
    return out


def main() -> None:
    e = load_env(ENV_PATH)
    cs = (
        f"DRIVER={{ODBC Driver 17 for SQL Server}};"
        f"SERVER={e['SQL_SERVER']};DATABASE={e['SQL_DATABASE']};"
        f"UID={e['SQL_USER']};PWD={e['SQL_PASSWORD']};TrustServerCertificate=yes"
    )
    cn = pyodbc.connect(cs, timeout=20)
    cur = cn.cursor()
    for doc in ("PCT26-0345", "PCT26-0346"):
        cur.execute(
            f"SELECT [No_],[Buy-from Vendor Name],[Order Date] FROM [{T_HDR}] WHERE [No_]=?",
            (doc,),
        )
        print("HEADER", doc, cur.fetchone())
        cur.execute(
            f"""
            SELECT [Line No_],[Type],[No_],[Description],[Quantity],[Direct Unit Cost],[Line Amount]
            FROM [{T_LINE}] WHERE [Document No_]=? ORDER BY [Line No_]
            """,
            (doc,),
        )
        rows = cur.fetchall()
        print(f"  lines count={len(rows)}")
        for r in rows:
            print(" ", r)
    cn.close()


if __name__ == "__main__":
    main()