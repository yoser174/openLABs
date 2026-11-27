#!/usr/bin/env python3
"""Migrasi schema + data MySQL 5.6 -> PostgreSQL.

Contoh:
  set MYSQL_PWD=...
  python db/tools/migrate_mysql_to_pg.py --dry-run
  python db/tools/migrate_mysql_to_pg.py --pg-owner lis_owner

Tanpa --pg-password, script memakai PGPASSWORD / pgpass libpq. Untuk prompt
interaktif, pakai --ask-pg-password (dan --ask-mysql-password untuk MySQL).
"""

from __future__ import annotations

import argparse
import getpass
import os
import re
import sys
import time
from collections import OrderedDict
from pathlib import Path

try:
    import pymysql
    from pymysql.constants import FIELD_TYPE
    from pymysql.converters import conversions
    from pymysql.cursors import DictCursor, SSCursor
except ImportError:
    sys.exit("PyMySQL belum terpasang: python -m pip install --user PyMySQL")

try:
    import psycopg
except ImportError:
    sys.exit("psycopg belum terpasang: python -m pip install psycopg[binary]")


ZERO_DATE = "0000-00-00"
NUMERIC_TYPES = ("smallint", "integer", "bigint", "real", "double precision")
TEXT_TYPES = ("text", "varchar", "char")
PG_RESERVED = {
    "all", "and", "any", "as", "between", "by", "case", "check", "constraint",
    "cross", "default", "delete", "distinct", "do", "else", "end", "except",
    "exists", "false", "fetch", "for", "grant", "group", "having", "in",
    "index", "inner", "insert", "intersect", "into", "is", "join", "language",
    "lateral", "left", "like", "not", "null", "on", "or", "order", "outer",
    "over", "references", "returning", "revoke", "right", "role", "schema",
    "session", "set", "some", "table", "then", "trigger", "true", "union",
    "unique", "update", "user", "using", "values", "view", "when", "where",
    "window", "with",
}


def q(name: str) -> str:
    return '"' + name.replace('"', '""') + '"'


def sql_lit(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


def sanitize(name: str) -> str:
    s = re.sub(r"[^0-9A-Za-z_]+", "_", name).strip("_").lower()
    if not s:
        s = "obj"
    if s[0].isdigit():
        s = "_" + s
    return s[:63]


def unique_name(base: str, used: set[str]) -> str:
    base = base[:63]
    if base not in used:
        used.add(base)
        return base
    i = 2
    while True:
        suffix = f"_{i}"
        candidate = base[: 63 - len(suffix)] + suffix
        if candidate not in used:
            used.add(candidate)
            return candidate
        i += 1


def short(name: str) -> str:
    return name[:63]


def parse_args() -> argparse.Namespace:
    root = Path(__file__).resolve().parents[2]
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--mysql-host", default=os.getenv("MYSQL_HOST", "127.0.0.1"))
    p.add_argument("--mysql-port", type=int, default=int(os.getenv("MYSQL_PORT", "3306")))
    p.add_argument("--mysql-user", default=os.getenv("MYSQL_USER", "lisUsr"))
    p.add_argument("--mysql-password", default=os.getenv("MYSQL_PWD"))
    p.add_argument("--ask-mysql-password", action="store_true",
                   help="minta password MySQL secara interaktif (default: MYSQL_PWD)")
    p.add_argument("--mysql-db", default=os.getenv("MYSQL_DB", "openlab"))

    p.add_argument("--pg-host", default=os.getenv("PGHOST", "127.0.0.1"))
    p.add_argument("--pg-port", type=int, default=int(os.getenv("PGPORT", "5432")))
    p.add_argument("--pg-user", default=os.getenv("PGUSER", "postgres"))
    p.add_argument("--pg-password", default=os.getenv("PGPASSWORD"))
    p.add_argument("--ask-pg-password", action="store_true",
                   help="minta password PostgreSQL secara interaktif (default: PGPASSWORD/pgpass)")
    p.add_argument("--pg-db", default=os.getenv("PGDATABASE", "openlab"))
    p.add_argument("--pg-schema", default="lis")
    p.add_argument("--pg-owner", default="lis_owner")
    p.add_argument("--create-db", action="store_true")

    p.add_argument("--tables", default="", help="daftar tabel dipisah koma")
    p.add_argument("--exclude-tables", default="", help="daftar tabel dipisah koma")
    p.add_argument("--dry-run", action="store_true", help="hanya generate SQL, tanpa PostgreSQL")
    p.add_argument("--schema-only", action="store_true")
    p.add_argument("--data-only", action="store_true")
    p.add_argument("--no-post", action="store_true", help="jangan buat index/FK/identity/trigger")
    p.add_argument("--truncate", action="store_true", help="TRUNCATE sebelum COPY (resume per tabel)")
    p.add_argument("--continue-on-error", action="store_true", help="lanjut ke tabel berikutnya")
    p.add_argument("--drop-schema", action="store_true", help="DROP SCHEMA CASCADE sebelum migrasi")
    p.add_argument("--yes", action="store_true", help="konfirmasi untuk --drop-schema")
    p.add_argument("--batch-size", type=int, default=10000)
    p.add_argument("--output-dir", default=str(root / "db" / "generated"))
    return p.parse_args()


def mysql_conv() -> dict:
    conv = conversions.copy()
    for attr in ("DATE", "DATETIME", "TIMESTAMP", "TIME", "NEWDATE"):
        ft = getattr(FIELD_TYPE, attr, None)
        if ft is not None:
            conv[ft] = str
    return conv


def connect_mysql(args: argparse.Namespace, stream: bool = False):
    kwargs = dict(
        host=args.mysql_host,
        port=args.mysql_port,
        user=args.mysql_user,
        password=args.mysql_password,
        database=args.mysql_db,
        charset="utf8mb4",
        use_unicode=True,
        autocommit=True,
        conv=mysql_conv(),
        connect_timeout=10,
        read_timeout=3600,
        write_timeout=3600,
        cursorclass=SSCursor if stream else DictCursor,
    )
    return pymysql.connect(**kwargs)


def fetch_metadata(conn) -> dict:
    with conn.cursor() as cur:
        cur.execute(
            """
            SELECT TABLE_NAME, ENGINE, TABLE_COLLATION, AUTO_INCREMENT,
                   TABLE_ROWS, DATA_LENGTH, INDEX_LENGTH
              FROM information_schema.TABLES
             WHERE TABLE_SCHEMA=%s AND TABLE_TYPE='BASE TABLE'
             ORDER BY TABLE_NAME
            """,
            (conn.db.decode() if isinstance(conn.db, bytes) else conn.db,),
        )
        tables = OrderedDict((r["TABLE_NAME"], r) for r in cur.fetchall())

        cur.execute(
            """
            SELECT TABLE_NAME, COLUMN_NAME, ORDINAL_POSITION, COLUMN_DEFAULT,
                   IS_NULLABLE, DATA_TYPE, COLUMN_TYPE, CHARACTER_MAXIMUM_LENGTH,
                   NUMERIC_PRECISION, NUMERIC_SCALE, DATETIME_PRECISION,
                   COLUMN_KEY, EXTRA, CHARACTER_SET_NAME, COLLATION_NAME
              FROM information_schema.COLUMNS
             WHERE TABLE_SCHEMA=%s
             ORDER BY TABLE_NAME, ORDINAL_POSITION
            """,
            (conn.db.decode() if isinstance(conn.db, bytes) else conn.db,),
        )
        columns = OrderedDict()
        for r in cur.fetchall():
            columns.setdefault(r["TABLE_NAME"], []).append(r)

        cur.execute(
            """
            SELECT TABLE_NAME, INDEX_NAME, NON_UNIQUE, SEQ_IN_INDEX,
                   COLUMN_NAME, SUB_PART, INDEX_TYPE
              FROM information_schema.STATISTICS
             WHERE TABLE_SCHEMA=%s
             ORDER BY TABLE_NAME, INDEX_NAME, SEQ_IN_INDEX
            """,
            (conn.db.decode() if isinstance(conn.db, bytes) else conn.db,),
        )
        indexes = OrderedDict()
        for r in cur.fetchall():
            indexes.setdefault(r["TABLE_NAME"], OrderedDict()).setdefault(
                r["INDEX_NAME"], []
            ).append(r)

        cur.execute(
            """
            SELECT k.TABLE_NAME, k.CONSTRAINT_NAME, k.COLUMN_NAME,
                   k.ORDINAL_POSITION, k.REFERENCED_TABLE_NAME,
                   k.REFERENCED_COLUMN_NAME, r.UPDATE_RULE, r.DELETE_RULE
              FROM information_schema.KEY_COLUMN_USAGE k
              JOIN information_schema.REFERENTIAL_CONSTRAINTS r
                ON r.CONSTRAINT_SCHEMA=k.CONSTRAINT_SCHEMA
               AND r.CONSTRAINT_NAME=k.CONSTRAINT_NAME
             WHERE k.TABLE_SCHEMA=%s AND k.REFERENCED_TABLE_NAME IS NOT NULL
             ORDER BY k.TABLE_NAME, k.CONSTRAINT_NAME, k.ORDINAL_POSITION
            """,
            (conn.db.decode() if isinstance(conn.db, bytes) else conn.db,),
        )
        fks = cur.fetchall()

        cur.execute(
            "SELECT TABLE_NAME FROM information_schema.VIEWS WHERE TABLE_SCHEMA=%s ORDER BY TABLE_NAME",
            (conn.db.decode() if isinstance(conn.db, bytes) else conn.db,),
        )
        views = [r["TABLE_NAME"] for r in cur.fetchall()]

        cur.execute(
            "SELECT TRIGGER_NAME, EVENT_OBJECT_TABLE FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA=%s ORDER BY TRIGGER_NAME",
            (conn.db.decode() if isinstance(conn.db, bytes) else conn.db,),
        )
        triggers = cur.fetchall()

        cur.execute(
            "SELECT ROUTINE_NAME, ROUTINE_TYPE FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA=%s ORDER BY ROUTINE_TYPE, ROUTINE_NAME",
            (conn.db.decode() if isinstance(conn.db, bytes) else conn.db,),
        )
        routines = cur.fetchall()

        cur.execute(
            "SELECT EVENT_NAME FROM information_schema.EVENTS WHERE EVENT_SCHEMA=%s ORDER BY EVENT_NAME",
            (conn.db.decode() if isinstance(conn.db, bytes) else conn.db,),
        )
        events = [r["EVENT_NAME"] for r in cur.fetchall()]

    return {
        "tables": tables,
        "columns": columns,
        "indexes": indexes,
        "fks": fks,
        "views": views,
        "triggers": triggers,
        "routines": routines,
        "events": events,
    }


def pg_type(col: dict) -> str:
    dt = (col["DATA_TYPE"] or "").lower()
    ct = (col["COLUMN_TYPE"] or "").lower()

    if dt == "tinyint":
        return "smallint"
    if dt == "smallint":
        return "integer" if "unsigned" in ct else "smallint"
    if dt == "mediumint":
        return "integer"
    if dt == "int":
        return "bigint" if "unsigned" in ct else "integer"
    if dt == "bigint":
        return "numeric(20,0)" if "unsigned" in ct else "bigint"
    if dt == "decimal":
        p = int(col["NUMERIC_PRECISION"] or 10)
        s = int(col["NUMERIC_SCALE"] or 0)
        return f"numeric({p},{s})"
    if dt == "float":
        return "real"
    if dt == "double":
        return "double precision"
    if dt in ("char", "varchar"):
        n = int(col["CHARACTER_MAXIMUM_LENGTH"] or 0)
        if n <= 0:
            return "text"
        return f"{dt}({n})"
    if dt in ("tinytext", "text", "mediumtext", "longtext"):
        return "text"
    if dt in ("binary", "varbinary"):
        return "bytea"
    if dt in ("tinyblob", "blob", "mediumblob", "longblob"):
        return "bytea"
    if dt == "date":
        return "date"
    if dt in ("datetime", "timestamp"):
        return "timestamp"
    if dt == "time":
        return "time"
    if dt == "year":
        return "smallint"
    if dt == "bit":
        bits = int(col["NUMERIC_PRECISION"] or 1)
        return "boolean" if bits == 1 else f"bit({bits})"
    if dt == "json":
        return "jsonb"
    if dt in ("enum", "set"):
        return "text"
    if dt in ("geometry", "point", "linestring", "polygon", "multipoint",
              "multilinestring", "multipolygon", "geometrycollection"):
        return "bytea"
    return "text"


def enum_values(column_type: str) -> list[str]:
    values = []
    for raw in re.findall(r"'((?:[^'\\]|\\.)*)'", column_type or ""):
        values.append(raw.replace("\\'", "'").replace("\\\\", "\\"))
    return values


def default_sql(col: dict, pgtype: str) -> str:
    extra = (col["EXTRA"] or "").lower()
    if "auto_increment" in extra:
        return ""
    raw = col["COLUMN_DEFAULT"]
    if raw is None:
        return ""
    value = str(raw)
    if value.upper() == "NULL":
        return ""
    if value.upper().startswith("CURRENT_TIMESTAMP"):
        return " DEFAULT CURRENT_TIMESTAMP"
    if value.startswith(ZERO_DATE):
        return ""
    if pgtype == "boolean":
        if value in ("0", "b'0'", "false", "False"):
            return " DEFAULT false"
        return " DEFAULT true"
    if pgtype.startswith(NUMERIC_TYPES) or pgtype.startswith("numeric"):
        if re.fullmatch(r"-?\d+(\.\d+)?", value):
            return f" DEFAULT {value}"
        return ""
    if pgtype.startswith("bit"):
        return ""
    if pgtype in ("date", "timestamp", "time") or pgtype.startswith(TEXT_TYPES):
        return " DEFAULT " + sql_lit(value)
    return ""


def column_ddl(col: dict) -> str:
    pgtype = col["PG_TYPE"]
    extra = (col["EXTRA"] or "").lower()
    identity = "auto_increment" in extra
    if identity and pgtype.startswith("numeric"):
        pgtype = "bigint"
    nullable = col["IS_NULLABLE"] == "YES"
    if pgtype in ("date", "timestamp", "time"):
        nullable = True

    parts = [q(col["PG_NAME"]), pgtype]
    if identity:
        parts.append("GENERATED BY DEFAULT AS IDENTITY")
    else:
        parts.append(default_sql(col, pgtype).strip())
    if not nullable and not identity:
        parts.append("NOT NULL")
    return " ".join(p for p in parts if p)


def build_names(meta: dict, selected: list[str]) -> tuple[dict, list[str], list[str]]:
    table_pg = {}
    used_tables = set()
    renamed = []
    reserved = []
    for t in selected:
        original = t
        mapped = unique_name(sanitize(t), used_tables)
        table_pg[t] = mapped
        if mapped != t:
            renamed.append(f"table {t} -> {mapped}")
        if mapped in PG_RESERVED:
            reserved.append(f"table {mapped}")

    for t in selected:
        used_cols = set()
        for col in meta["columns"][t]:
            original = col["COLUMN_NAME"]
            mapped = unique_name(sanitize(original), used_cols)
            col["PG_NAME"] = mapped
            col["PG_TYPE"] = pg_type(col)
            if mapped != original:
                renamed.append(f"{t}.{original} -> {mapped}")
            if mapped in PG_RESERVED:
                reserved.append(f"{table_pg[t]}.{mapped}")
    return table_pg, renamed, reserved


def build_table_ddl(meta: dict, table: str, table_pg: dict) -> list[str]:
    qt = q(table_pg[table])
    cols = meta["columns"][table]
    lines = [f"CREATE TABLE {qt} ("]
    body = []
    for col in cols:
        body.append("  " + column_ddl(col))

    pk = meta["indexes"].get(table, {}).get("PRIMARY")
    if pk:
        pk_cols = [q(next(c["PG_NAME"] for c in cols if c["COLUMN_NAME"] == r["COLUMN_NAME"])) for r in pk]
        body.append(f"  CONSTRAINT {q(short('pk_' + table_pg[table]))} PRIMARY KEY ({', '.join(pk_cols)})")

    for col in cols:
        if (col["DATA_TYPE"] or "").lower() == "enum":
            vals = enum_values(col["COLUMN_TYPE"])
            if vals:
                body.append(
                    f"  CONSTRAINT {q(short('chk_' + table_pg[table] + '_' + col['PG_NAME']))} "
                    f"CHECK ({q(col['PG_NAME'])} IN ({', '.join(sql_lit(v) for v in vals)}))"
                )

    lines.append(",\n".join(body))
    lines.append(");")
    return lines


def build_index_sql(meta: dict, selected: list[str], table_pg: dict) -> tuple[list[str], list[str]]:
    stmts = []
    skipped = []
    used_names = set()
    for t in selected:
        for idx_name, rows in meta["indexes"].get(t, {}).items():
            if idx_name == "PRIMARY":
                continue
            if any((r["INDEX_TYPE"] or "").upper() in ("FULLTEXT", "SPATIAL") for r in rows):
                skipped.append(f"{t}.{idx_name}: FULLTEXT/SPATIAL tidak didukung")
                continue
            if any(r["SUB_PART"] is not None for r in rows):
                skipped.append(f"{t}.{idx_name}: prefix index (SUB_PART) tidak dibuat")
                continue
            cols = []
            for r in rows:
                col = next((c for c in meta["columns"][t] if c["COLUMN_NAME"] == r["COLUMN_NAME"]), None)
                if col is None:
                    cols = []
                    break
                cols.append(col)
            if not cols:
                continue
            unique = all(int(r["NON_UNIQUE"]) == 0 for r in rows)
            base = ("uq_" if unique else "idx_") + table_pg[t] + "_" + "_".join(c["PG_NAME"] for c in cols)
            name = unique_name(base, used_names)
            collist = ", ".join(q(c["PG_NAME"]) for c in cols)
            stmts.append(
                f"CREATE {'UNIQUE ' if unique else ''}INDEX IF NOT EXISTS {q(name)} "
                f"ON {q(table_pg[t])} ({collist});"
            )
    return stmts, skipped


def build_fk_sql(meta: dict, selected: list[str], table_pg: dict) -> tuple[list[str], list[dict]]:
    grouped = OrderedDict()
    for r in meta["fks"]:
        key = (r["TABLE_NAME"], r["CONSTRAINT_NAME"])
        grouped.setdefault(key, []).append(r)

    stmts = []
    skipped = []
    used_names = set()
    for (table, constraint), rows in grouped.items():
        if table not in table_pg:
            skipped.append(f"{table}.{constraint}: tabel tidak ikut migrasi")
            continue
        ref_table = rows[0]["REFERENCED_TABLE_NAME"]
        if ref_table not in table_pg:
            skipped.append(f"{table}.{constraint}: tabel referensi {ref_table} tidak ikut migrasi")
            continue
        cols = []
        ref_cols = []
        for r in rows:
            col = next((c for c in meta["columns"][table] if c["COLUMN_NAME"] == r["COLUMN_NAME"]), None)
            ref_col = next(
                (c for c in meta["columns"][ref_table] if c["COLUMN_NAME"] == r["REFERENCED_COLUMN_NAME"]),
                None,
            )
            if col is None or ref_col is None:
                cols = []
                break
            cols.append(col["PG_NAME"])
            ref_cols.append(ref_col["PG_NAME"])
        if not cols:
            continue
        name = unique_name("fk_" + table_pg[table] + "_" + "_".join(cols), used_names)
        on_update = rows[0]["UPDATE_RULE"] or "NO ACTION"
        on_delete = rows[0]["DELETE_RULE"] or "NO ACTION"
        stmts.append(f"ALTER TABLE {q(table_pg[table])} DROP CONSTRAINT IF EXISTS {q(name)};")
        stmts.append(
            f"ALTER TABLE {q(table_pg[table])} ADD CONSTRAINT {q(name)} "
            f"FOREIGN KEY ({', '.join(q(c) for c in cols)}) "
            f"REFERENCES {q(table_pg[ref_table])} ({', '.join(q(c) for c in ref_cols)}) "
            f"ON UPDATE {on_update} ON DELETE {on_delete} NOT VALID;"
        )
    return stmts, skipped


def build_touch_sql(meta: dict, selected: list[str], table_pg: dict) -> list[str]:
    stmts = []
    used = set()
    for t in selected:
        cols = [c for c in meta["columns"][t] if "on update" in (c["EXTRA"] or "").lower()]
        if not cols:
            continue
        fn = unique_name("tg_touch_" + table_pg[t], used)
        trig = unique_name("trg_touch_" + table_pg[t], used)
        sets = "\n  ".join(f"NEW.{q(c['PG_NAME'])} := CURRENT_TIMESTAMP;" for c in cols)
        stmts.append(
            f"CREATE OR REPLACE FUNCTION {q(fn)}() RETURNS trigger LANGUAGE plpgsql AS $fn$\n"
            f"BEGIN\n  {sets}\n  RETURN NEW;\nEND\n$fn$;"
        )
        stmts.append(f"DROP TRIGGER IF EXISTS {q(trig)} ON {q(table_pg[t])};")
        stmts.append(
            f"CREATE TRIGGER {q(trig)} BEFORE UPDATE ON {q(table_pg[t])} "
            f"FOR EACH ROW EXECUTE FUNCTION {q(fn)}();"
        )
    return stmts


def write_file(path: Path, lines: list[str]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def bt(name: str) -> str:
    return "`" + name.replace("`", "``") + "`"


def dump_mysql_objects(conn, meta: dict) -> list[str]:
    lines = [
        "-- Objek MySQL yang perlu diporting manual ke PostgreSQL.",
        "-- View/trigger/routine/event TIDAK dieksekusi otomatis oleh tool.",
        "",
    ]

    def show_create(cur, sql: str) -> str:
        try:
            cur.execute(sql)
            row = cur.fetchone()
            return next(
                (v for v in row.values() if isinstance(v, str) and v.startswith("CREATE")),
                "-- tidak ada definisi yang terbaca",
            )
        except Exception as exc:
            return f"-- GAGAL membaca definisi: {exc}"

    with conn.cursor() as cur:
        for view in meta["views"]:
            create = show_create(cur, f"SHOW CREATE VIEW {bt(view)}")
            lines.append(f"-- ===== VIEW {view} =====")
            lines.extend("-- " + line for line in create.splitlines())
            lines.append("")
        for trig in meta["triggers"]:
            name = trig["TRIGGER_NAME"]
            create = show_create(cur, f"SHOW CREATE TRIGGER {bt(name)}")
            lines.append(f"-- ===== TRIGGER {name} ({trig['EVENT_OBJECT_TABLE']}) =====")
            lines.extend("-- " + line for line in create.splitlines())
            lines.append("")
        for routine in meta["routines"]:
            kind = routine["ROUTINE_TYPE"].upper()
            name = routine["ROUTINE_NAME"]
            create = show_create(cur, f"SHOW CREATE {kind} {bt(name)}")
            lines.append(f"-- ===== {kind} {name} =====")
            lines.extend("-- " + line for line in create.splitlines())
            lines.append("")
        for event in meta["events"]:
            lines.append(f"-- EVENT {event} (porting manual)")
    return lines


def connect_pg(args: argparse.Namespace):
    kwargs = dict(
        host=args.pg_host,
        port=args.pg_port,
        user=args.pg_user,
        dbname=args.pg_db,
        connect_timeout=10,
        autocommit=True,
    )
    if args.pg_password:
        kwargs["password"] = args.pg_password
    return psycopg.connect(**kwargs)


def ensure_database(args: argparse.Namespace) -> None:
    kwargs = dict(host=args.pg_host, port=args.pg_port, user=args.pg_user,
                  dbname="postgres", connect_timeout=10)
    if args.pg_password:
        kwargs["password"] = args.pg_password
    with psycopg.connect(**kwargs, autocommit=True) as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT 1 FROM pg_database WHERE datname=%s", (args.pg_db,))
            if cur.fetchone() is None:
                cur.execute(f"CREATE DATABASE {q(args.pg_db)} ENCODING 'UTF8' TEMPLATE template0")


def prepare_pg(conn, args: argparse.Namespace) -> None:
    with conn.cursor() as cur:
        if args.drop_schema:
            cur.execute(f"DROP SCHEMA IF EXISTS {q(args.pg_schema)} CASCADE")
        cur.execute(f"CREATE SCHEMA IF NOT EXISTS {q(args.pg_schema)}")
        if args.pg_owner:
            cur.execute("SELECT 1 FROM pg_roles WHERE rolname=%s", (args.pg_owner,))
            if cur.fetchone():
                cur.execute(f"ALTER SCHEMA {q(args.pg_schema)} OWNER TO {q(args.pg_owner)}")
                cur.execute(f"SET ROLE {q(args.pg_owner)}")
            else:
                print(f"peringatan: role {args.pg_owner} tidak ada, lanjut sebagai user saat ini")
        cur.execute(f"SET search_path TO {q(args.pg_schema)}, public")
        cur.execute("SET client_encoding TO 'UTF8'")
        cur.execute("SET datestyle TO 'ISO, YMD'")


def existing_tables(conn, schema: str) -> int:
    with conn.cursor() as cur:
        cur.execute(
            "SELECT count(*) FROM information_schema.tables WHERE table_schema=%s",
            (schema,),
        )
        return cur.fetchone()[0]


def convert_value(value, col: dict, stats: dict):
    if value is None:
        return None
    pt = col["PG_TYPE"]
    if pt in ("date", "timestamp", "time"):
        if isinstance(value, str) and value.startswith(ZERO_DATE):
            stats["zero_dates"] += 1
            return None
        return value
    if pt.startswith("numeric") or pt in NUMERIC_TYPES:
        if value == "":
            stats["empty_numeric"] += 1
            return None
        if isinstance(value, (bytes, bytearray)):
            return int.from_bytes(value, "big")
        return value
    if pt == "bytea":
        return value if isinstance(value, (bytes, bytearray)) else str(value).encode("utf-8")
    if pt == "text" or pt.startswith(TEXT_TYPES):
        if isinstance(value, bytes):
            value = value.decode("utf-8", "replace")
        if "\x00" in value:
            stats["nul"] += 1
            value = value.replace("\x00", "")
        return value
    if pt == "boolean":
        if isinstance(value, (bytes, bytearray)):
            return any(value)
        return bool(value)
    return value


def copy_table(pg_conn, mysql_stream, args, table: str, table_pg: dict, meta: dict, stats: dict) -> int:
    cols = meta["columns"][table]
    select_cols = ", ".join(f"`{c['COLUMN_NAME']}`" for c in cols)
    qt = q(table_pg[table])
    copy_sql = f"COPY {qt} ({', '.join(q(c['PG_NAME']) for c in cols)}) FROM STDIN"

    count = 0
    with mysql_stream.cursor() as mcur:
        mcur.execute(f"SELECT {select_cols} FROM `{table}`")
        with pg_conn.transaction():
            with pg_conn.cursor() as pcur:
                if args.truncate:
                    pcur.execute(f"TRUNCATE {qt} RESTART IDENTITY")
                with pcur.copy(copy_sql) as cp:
                    while True:
                        rows = mcur.fetchmany(args.batch_size)
                        if not rows:
                            break
                        for row in rows:
                            cp.write_row([convert_value(v, c, stats) for v, c in zip(row, cols)])
                            count += 1
    return count


def main() -> None:
    args = parse_args()
    if args.drop_schema and not args.yes:
        sys.exit("--drop-schema butuh --yes")
    if args.schema_only and args.data_only:
        sys.exit("--schema-only dan --data-only tidak bisa digabung")
    if not args.mysql_password and args.ask_mysql_password:
        args.mysql_password = getpass.getpass("MySQL password: ")
    if not args.mysql_password:
        sys.exit("MySQL password kosong: set MYSQL_PWD, --mysql-password, atau --ask-mysql-password")

    out_dir = Path(args.output_dir)
    print(f"membaca metadata MySQL {args.mysql_host}:{args.mysql_port}/{args.mysql_db} ...")
    meta_conn = connect_mysql(args)
    try:
        meta = fetch_metadata(meta_conn)
        objects_lines = dump_mysql_objects(meta_conn, meta)
    finally:
        meta_conn.close()

    all_tables = list(meta["tables"].keys())
    include = {x.strip() for x in args.tables.split(",") if x.strip()}
    exclude = {x.strip() for x in args.exclude_tables.split(",") if x.strip()}
    unknown = include - set(all_tables)
    if unknown:
        sys.exit(f"tabel tidak ditemukan: {', '.join(sorted(unknown))}")
    selected = [t for t in all_tables if (not include or t in include) and t not in exclude]

    table_pg, renamed, reserved = build_names(meta, selected)

    schema_lines = [
        "-- Generated by db/tools/migrate_mysql_to_pg.py",
        f"-- Source: {args.mysql_db} @ {args.mysql_host}:{args.mysql_port}",
        f"-- Tables: {len(selected)}",
        "SET client_encoding TO 'UTF8';",
        "SET datestyle TO 'ISO, YMD';",
        f"CREATE SCHEMA IF NOT EXISTS {q(args.pg_schema)};",
        f"SET search_path TO {q(args.pg_schema)}, public;",
        "",
    ]
    for t in selected:
        schema_lines.extend(build_table_ddl(meta, t, table_pg))
        schema_lines.append("")

    index_stmts, skipped_indexes = build_index_sql(meta, selected, table_pg)
    fk_stmts, skipped_fks = build_fk_sql(meta, selected, table_pg)
    touch_stmts = build_touch_sql(meta, selected, table_pg)

    post_lines = [
        "-- Jalankan setelah data selesai dimuat.",
        f"SET search_path TO {q(args.pg_schema)}, public;",
        "",
        "-- Index",
    ]
    post_lines.extend(index_stmts)
    post_lines.extend(["", "-- Foreign key (NOT VALID; validasi setelah data bersih)"])
    post_lines.extend(fk_stmts)
    post_lines.extend(["", "-- Trigger ON UPDATE CURRENT_TIMESTAMP"])
    post_lines.extend(touch_stmts)

    identity_stmts = []
    for t in selected:
        auto_cols = [c for c in meta["columns"][t] if "auto_increment" in (c["EXTRA"] or "").lower()]
        for c in auto_cols:
            auto_inc = meta["tables"][t]["AUTO_INCREMENT"]
            auto_expr = "0" if auto_inc is None else str(int(auto_inc))
            max_expr = f"(SELECT COALESCE(MAX({q(c['PG_NAME'])}),0)+1 FROM {q(table_pg[t])})"
            identity_stmts.append(
                f"SELECT setval(pg_get_serial_sequence({sql_lit(args.pg_schema + '.' + q(table_pg[t]))}, "
                f"{sql_lit(c['PG_NAME'])}), GREATEST({auto_expr}, {max_expr}, 1), false);"
            )
    post_lines.extend(["", "-- Identity sequence"])
    post_lines.extend(identity_stmts)

    write_file(out_dir / "schema.sql", schema_lines)
    write_file(out_dir / "post_load.sql", post_lines)
    write_file(out_dir / "mysql_objects.sql", objects_lines)

    report = [
        f"MySQL: {args.mysql_host}:{args.mysql_port}/{args.mysql_db}",
        f"Tabel: {len(selected)} dari {len(all_tables)}",
        f"Mode: {'dry-run' if args.dry_run else ('schema-only' if args.schema_only else ('data-only' if args.data_only else 'full'))}",
        "",
        f"Renamed identifiers: {len(renamed)}",
        *[f"  {x}" for x in renamed[:200]],
    ]
    if len(renamed) > 200:
        report.append(f"  ... {len(renamed) - 200} lainnya")
    report.extend(["", f"Index dilewati: {len(skipped_indexes)}", *[f"  {x}" for x in skipped_indexes]])
    report.extend(["", f"FK dilewati: {len(skipped_fks)}", *[f"  {x}" for x in skipped_fks]])
    report.extend(["", f"Nama reserved PostgreSQL: {len(reserved)}", *[f"  {x}" for x in reserved]])
    myisam = [t for t in selected if (meta["tables"][t]["ENGINE"] or "").upper() != "INNODB"]
    report.extend(["", f"Tabel non-InnoDB: {len(myisam)} (snapshot tidak konsisten bila aplikasi menulis)"])
    report.extend(["", "View/trigger/routine/event ada di mysql_objects.sql"])
    report.extend(["", "Kolom date/time dibuat nullable agar zero-date bisa menjadi NULL."])

    if args.dry_run:
        write_file(out_dir / "report.txt", report)
        print(f"dry-run selesai: {out_dir}")
        return

    if not args.pg_password and args.ask_pg_password:
        args.pg_password = getpass.getpass("PostgreSQL password: ")

    if args.create_db:
        ensure_database(args)

    pg_conn = connect_pg(args)
    try:
        prepare_pg(pg_conn, args)
        if not args.data_only:
            n = existing_tables(pg_conn, args.pg_schema)
            if n and not args.drop_schema:
                sys.exit(
                    f"schema {args.pg_schema} sudah berisi {n} tabel; "
                    "pakai --drop-schema --yes atau --data-only"
                )

        if not args.data_only:
            print("membuat tabel ...")
            for t in selected:
                with pg_conn.transaction():
                    with pg_conn.cursor() as cur:
                        cur.execute("\n".join(build_table_ddl(meta, t, table_pg)))
            print(f"{len(selected)} tabel dibuat")

        if not args.schema_only:
            stats = {"zero_dates": 0, "empty_numeric": 0, "nul": 0}
            mysql_stream = connect_mysql(args, stream=True)
            copied = {}
            try:
                print("memuat data ...")
                for i, t in enumerate(selected, 1):
                    started = time.time()
                    try:
                        count = copy_table(pg_conn, mysql_stream, args, t, table_pg, meta, stats)
                    except Exception as exc:
                        print(f"  GAGAL {t}: {exc}")
                        report.append(f"COPY gagal {t}: {exc}")
                        if not args.continue_on_error:
                            raise
                        count = -1
                    copied[t] = count
                    if count >= 0:
                        print(f"  [{i}/{len(selected)}] {t}: {count} baris ({time.time()-started:.1f}s)")
            finally:
                mysql_stream.close()
            report.extend(["", "Zero date -> NULL: %d" % stats["zero_dates"],
                           "Numeric kosong -> NULL: %d" % stats["empty_numeric"],
                           "NUL di teks dibuang: %d" % stats["nul"],
                           "", "Baris disalin:"])
            report.extend(f"  {t}: {copied.get(t, '-')}" for t in selected)

        if not args.no_post:
            print("membuat index/FK/identity/trigger ...")
            errors = []
            with pg_conn.cursor() as cur:
                for stmt in index_stmts:
                    try:
                        with pg_conn.transaction():
                            cur.execute(stmt)
                    except Exception as exc:
                        errors.append(("index", stmt.splitlines()[0], str(exc).splitlines()[0]))
                for stmt in fk_stmts:
                    try:
                        with pg_conn.transaction():
                            cur.execute(stmt)
                    except Exception as exc:
                        errors.append(("fk", stmt.splitlines()[0], str(exc).splitlines()[0]))
                for stmt in identity_stmts:
                    try:
                        with pg_conn.transaction():
                            cur.execute(stmt)
                    except Exception as exc:
                        errors.append(("identity", stmt, str(exc).splitlines()[0]))
                for stmt in touch_stmts:
                    try:
                        with pg_conn.transaction():
                            cur.execute(stmt)
                    except Exception as exc:
                        errors.append(("trigger", stmt.splitlines()[0], str(exc).splitlines()[0]))
            report.extend(["", f"Error post-load: {len(errors)}"])
            report.extend(f"  {kind}: {label} -> {msg}" for kind, label, msg in errors)

        write_file(out_dir / "report.txt", report)
        print(f"selesai: {out_dir}")
    finally:
        pg_conn.close()


if __name__ == "__main__":
    main()
