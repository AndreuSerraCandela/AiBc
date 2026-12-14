"""Solo lectura: líneas del pedido PCT26-0345 en BC SQL."""
from pathlib import Path

import pyodbc

DOC_NO = "PCT26-0345"
COMPANY_PREFIX = "Malla Publicidad$"
ENV_PATH = Path(r"C:\Users\Andres\Source\Python\AgenteBc\db.local.env")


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
    cur.execute(
        """
        SELECT TABLE_NAME FROM INFORMATION_SCHEMA.TABLES
        WHERE TABLE_NAME LIKE '%Purchase Line%' AND TABLE_NAME NOT LIKE '%Archive%'
        ORDER BY TABLE_NAME
        """
    )
    tables = [r[0] for r in cur.fetchall() if r[0].startswith(COMPANY_PREFIX)]
    hits: list[tuple[str, int]] = []
    for t in tables:
        try:
            cur.execute(
                f"SELECT COUNT(*) FROM [{t}] WHERE [Document No_] = ?", (DOC_NO,)
            )
            c = int(cur.fetchone()[0])
            if c:
                hits.append((t, c))
        except pyodbc.Error:
            cn.rollback()
    print(f"Pedido {DOC_NO}: tablas con datos: {hits}")
    for t, _ in hits:
        if t.endswith("$ext"):
            continue
        cur.execute(
            f"""
            SELECT [Line No_],[Type],[No_],[Description],[Quantity],
                   [Direct Unit Cost],[Line Amount]
            FROM [{t}]
            WHERE [Document No_] = ?
            ORDER BY [Line No_]
            """,
            (DOC_NO,),
        )
        print(f"\n=== {t} ===")
        for row in cur.fetchall():
            print(row)
    cn.close()


if __name__ == "__main__":
    main()