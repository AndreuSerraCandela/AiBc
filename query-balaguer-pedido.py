"""Buscar pedido Balaguer / líneas PALOMO en BC SQL (solo lectura)."""
from pathlib import Path

import pyodbc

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
    cn = pyodbc.connect(cs, timeout=30)
    cur = cn.cursor()

    cur.execute(
        """
        SELECT TABLE_NAME FROM INFORMATION_SCHEMA.TABLES
        WHERE TABLE_NAME LIKE '%Purchase Line%' AND TABLE_NAME NOT LIKE '%Archive%'
          AND TABLE_NAME NOT LIKE '%$ext'
        """
    )
    line_tables = [r[0] for r in cur.fetchall()]
    palomo: list[tuple[str, str]] = []
    for t in line_tables:
        try:
            cur.execute(
                f"SELECT TOP 1 [Document No_] FROM [{t}] WHERE [Description] LIKE ?",
                ("%PALOMO%",),
            )
            r = cur.fetchone()
            if r:
                palomo.append((t, r[0]))
        except pyodbc.Error:
            cn.rollback()
    print("PALOMO:", palomo[:15])

    for t, doc in palomo[:3]:
        cur.execute(
            f"""
            SELECT [Line No_],[Type],[No_],[Description],[Quantity],[Direct Unit Cost]
            FROM [{t}] WHERE [Document No_]=? ORDER BY [Line No_]
            """,
            (doc,),
        )
        print(f"\n--- {t} doc {doc} ---")
        for row in cur.fetchall():
            print(row)

    cur.execute(
        """
        SELECT TABLE_NAME FROM INFORMATION_SCHEMA.TABLES
        WHERE TABLE_NAME LIKE '%Purchase Header%' AND TABLE_NAME NOT LIKE '%Archive%'
          AND TABLE_NAME NOT LIKE '%$ext'
        """
    )
    hdr_tables = [r[0] for r in cur.fetchall()]
    bal: list[tuple[str, list]] = []
    for t in hdr_tables:
        try:
            cur.execute(
                f"""
                SELECT TOP 5 [No_],[Buy-from Vendor Name],[Order Date]
                FROM [{t}]
                WHERE [Buy-from Vendor Name] LIKE ?
                ORDER BY [Order Date] DESC, [No_] DESC
                """,
                ("%BALAGUER%",),
            )
            rows = cur.fetchall()
            if rows:
                bal.append((t, rows))
        except pyodbc.Error:
            cn.rollback()
    print("\nHeaders BALAGUER:")
    for t, rows in bal[:8]:
        print(t, rows)

    # PCT26-0345 en todas las empresas (resumen líneas)
    print("\nPCT26-0345 por empresa (nº líneas):")
    for t in line_tables:
        try:
            cur.execute(
                f"SELECT COUNT(*) FROM [{t}] WHERE [Document No_]=?", ("PCT26-0345",)
            )
            c = int(cur.fetchone()[0])
            if c:
                company = t.split("$", 1)[0]
                print(company, c)
        except pyodbc.Error:
            cn.rollback()

    cn.close()


if __name__ == "__main__":
    main()