"""Convert MySQL test_grup dump into PostgreSQL upsert SQL.

Usage: python test_grup_convert.py <mysql_dump.sql> [output.sql]

The PG table lis.test_grup has no unique constraint on kode, so ON CONFLICT
is not usable. The generated script runs in one transaction:
  1. UPDATE existing rows from a VALUES list,
  2. INSERT only kode that do not exist yet.
Duplicate kode inside the dump are collapsed (last row wins).
"""

import re
import sys

ROW_RE = re.compile(r"\('((?:[^'\\]|\\.)*)',\s*(\d+)\)")


def unescape_sql(s: str) -> str:
    return s.replace("''", "'").replace("\\'", "'")


def parse_rows(path: str):
    text = open(path, encoding="utf-8", errors="replace").read()
    rows = ROW_RE.findall(text)
    if not rows:
        raise SystemExit("no rows found in " + path)
    values = {}
    for kode, grup_id in rows:
        values[unescape_sql(kode)] = int(grup_id)
    return rows, values


def sql_literal(s: str) -> str:
    return "'" + s.replace("'", "''") + "'"


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    src = sys.argv[1]
    dst = sys.argv[2] if len(sys.argv) > 2 else r"D:\tmp\test_grup_pg.sql"

    rows, values = parse_rows(src)
    items = sorted(values.items())
    values_sql = ",\n".join(
        "  (%s, %d)" % (sql_literal(k), g) for k, g in items)

    out = []
    out.append("-- test_grup: update existing kode, insert missing kode")
    out.append("-- source: %s (%d rows, %d unique kode)" % (src, len(rows), len(items)))
    out.append("begin;")
    out.append("")
    out.append("update lis.test_grup t")
    out.append("set grup_id = v.grup_id")
    out.append("from (values")
    out.append(values_sql)
    out.append(") as v(kode, grup_id)")
    out.append("where t.kode = v.kode;")
    out.append("")
    out.append("insert into lis.test_grup (kode, grup_id)")
    out.append("select v.kode, v.grup_id")
    out.append("from (values")
    out.append(values_sql)
    out.append(") as v(kode, grup_id)")
    out.append("where not exists (")
    out.append("  select 1 from lis.test_grup t where t.kode = v.kode);")
    out.append("")
    out.append("commit;")
    out.append("")

    with open(dst, "w", encoding="utf-8", newline="\r\n") as f:
        f.write("\n".join(out))
    print("rows=%d unique=%d -> %s" % (len(rows), len(items), dst))


if __name__ == "__main__":
    main()
