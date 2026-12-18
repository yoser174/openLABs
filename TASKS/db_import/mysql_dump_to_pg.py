#!/usr/bin/env python3
"""Konversi dump MySQL HeidiSQL (tabel grup/test/test_grup) menjadi script upsert PostgreSQL lis.*.

Dump sumber: hasil "Export database" HeidiSQL dari server MySQL legacy OpenLab
(192.168.5.43, MySQL 5.7). Output: satu script SQL idempotent yang menjadikan isi
dump sebagai acuan (upsert per PK, replace-per-kode untuk test_grup).

Pemakaian:
    python mysql_dump_to_pg.py D:\\tmp\\test_update.sql
    python mysql_dump_to_pg.py D:\\tmp\\test_update.sql --out D:\\tmp\\test_update_pg.sql --schema lis
"""

from __future__ import annotations

import argparse
import sys
from dataclasses import dataclass, field
from pathlib import Path

SUPPORTED_TABLES = ("grup", "test", "test_grup")

# Batasan panjang kolom lis.test (lihat \d lis.test di PG).
VARCHAR_LIMITS: dict[str, dict[str, int]] = {
    "test": {
        "id": 100,
        "kode": 14,
        "nama": 100,
        "nama_eng": 100,
        "abbreviation": 50,
        "satuan": 10,
        "satuan_si": 10,
        "metode": 50,
        "flag_rujukan": 1,
    },
    "grup": {"nama": 200},
    "test_grup": {"kode": 50},
}

NUMERIC_COLUMNS: dict[str, set[str]] = {
    "grup": {"id"},
    "test": {
        "ref_test_id",
        "specimen_id",
        "layanan_id",
        "kelompok_test_id",
        "level",
        "induk_kode_id",
        "jenis_sample_id",
        "konversi_si",
        "alat_id",
        "waktu_pengerjaan_hari",
        "tube_id",
        "flg_confidential",
        "organisasi_id",
    },
    "test_grup": {"grup_id"},
}

NOT_NULL_COLUMNS: dict[str, set[str]] = {
    "grup": {"id"},
    "test": {
        "id",
        "ref_test_id",
        "specimen_id",
        "layanan_id",
        "kelompok_test_id",
        "flg_paket",
        "level",
        "induk_kode_id",
        "cetak_nota",
        "cetak_hasil",
        "ada_subtest",
        "aktif",
        "ada_hasil",
        "ada_harga",
        "jenis_sample_id",
        "alat_id",
        "ada_subtest",
        "flag",
        "flg_confidential",
        "organisasi_id",
    },
    "test_grup": {"kode", "grup_id"},
}


@dataclass
class InsertBlock:
    table: str
    columns: list[str]
    rows: list[list[object]] = field(default_factory=list)


class DumpParseError(RuntimeError):
    pass


def read_text(path: Path) -> str:
    raw = path.read_bytes()
    for enc in ("utf-8-sig", "cp1252", "latin-1"):
        try:
            return raw.decode(enc)
        except UnicodeDecodeError:
            continue
    raise DumpParseError(f"Tidak bisa decode {path}")


def mysql_unescape(s: str) -> str:
    out: list[str] = []
    i = 0
    n = len(s)
    simple = {
        "0": "\0",
        "'": "'",
        '"': '"',
        "b": "\b",
        "n": "\n",
        "r": "\r",
        "t": "\t",
        "Z": "\x1a",
        "\\": "\\",
    }
    while i < n:
        ch = s[i]
        if ch == "\\" and i + 1 < n:
            nxt = s[i + 1]
            out.append(simple.get(nxt, nxt))
            i += 2
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def parse_insert_blocks(text: str) -> list[InsertBlock]:
    blocks: list[InsertBlock] = []
    pos = 0
    n = len(text)
    while True:
        idx = text.find("INSERT INTO", pos)
        if idx < 0:
            break
        i = idx + len("INSERT INTO")
        while i < n and text[i] in " \t\r\n":
            i += 1
        # nama tabel `x` atau x
        if text[i] == "`":
            end = text.index("`", i + 1)
            table = text[i + 1 : end]
            i = end + 1
        else:
            start = i
            while i < n and (text[i].isalnum() or text[i] == "_"):
                i += 1
            table = text[start:i]
        while i < n and text[i] in " \t\r\n":
            i += 1
        if text[i] != "(":
            raise DumpParseError(f"Kolom tabel {table!r} tidak ditemukan di offset {i}")
        end = text.index(")", i)
        columns = [c.strip().strip("`") for c in text[i + 1 : end].split(",")]
        i = end + 1
        while i < n and text[i] in " \t\r\n":
            i += 1
        if text[i : i + 6].upper() != "VALUES":
            raise DumpParseError(f"VALUES tidak ditemukan untuk tabel {table!r}")
        i += 6

        rows: list[list[object]] = []
        while True:
            while i < n and text[i] in " \t\r\n,":
                i += 1
            if i >= n:
                raise DumpParseError(f"Dump terpotong di tabel {table!r}")
            if text[i] == ";":
                i += 1
                break
            if text[i] != "(":
                raise DumpParseError(f"Harap '(' di offset {i} (tabel {table!r}): {text[i:i+40]!r}")
            i += 1
            values: list[object] = []
            while True:
                while i < n and text[i] in " \t\r\n":
                    i += 1
                if i >= n:
                    raise DumpParseError(f"Tuple terpotong di tabel {table!r}")
                ch = text[i]
                if ch == "'":
                    i += 1
                    buf: list[str] = []
                    while i < n:
                        c = text[i]
                        if c == "\\" and i + 1 < n:
                            buf.append(mysql_unescape(text[i : i + 2]))
                            i += 2
                            continue
                        if c == "'":
                            if i + 1 < n and text[i + 1] == "'":
                                buf.append("'")
                                i += 2
                                continue
                            i += 1
                            break
                        buf.append(c)
                        i += 1
                    values.append("".join(buf))
                else:
                    start = i
                    while i < n and text[i] not in ",)":
                        i += 1
                    token = text[start:i].strip()
                    if token.upper() == "NULL":
                        values.append(None)
                    elif token == "":
                        raise DumpParseError(f"Nilai kosong di tabel {table!r}")
                    else:
                        values.append(token)
                while i < n and text[i] in " \t\r\n":
                    i += 1
                if i < n and text[i] == ",":
                    i += 1
                    continue
                if i < n and text[i] == ")":
                    i += 1
                    break
                raise DumpParseError(f"Tuple rusak di tabel {table!r}: {text[i:i+40]!r}")
            rows.append(values)
        blocks.append(InsertBlock(table=table, columns=columns, rows=rows))
        pos = i
    return blocks


def pg_literal(value: object) -> str:
    if value is None:
        return "NULL"
    assert isinstance(value, str)
    return "'" + value.replace("'", "''") + "'"


def validate(block: InsertBlock, problems: list[str]) -> None:
    limits = VARCHAR_LIMITS.get(block.table, {})
    numeric = NUMERIC_COLUMNS.get(block.table, set())
    required = NOT_NULL_COLUMNS.get(block.table, set())
    for rowno, row in enumerate(block.rows, 1):
        if len(row) != len(block.columns):
            problems.append(
                f"{block.table} row#{rowno}: {len(row)} nilai, harap {len(block.columns)} kolom"
            )
            continue
        for col, val in zip(block.columns, row):
            if col in required and val is None:
                problems.append(f"{block.table} row#{rowno} col {col}: NULL padahal NOT NULL")
            if col in numeric and val == "":
                problems.append(f"{block.table} row#{rowno} col {col}: string kosong pada kolom numerik")
            if isinstance(val, str) and col in limits and len(val) > limits[col]:
                problems.append(
                    f"{block.table} row#{rowno} col {col}: panjang {len(val)} > {limits[col]}: {val!r}"
                )


def key_duplicates(block: InsertBlock, key_cols: list[str]) -> list[str]:
    idx = [block.columns.index(c) for c in key_cols]
    seen: set[tuple[object, ...]] = set()
    report: list[str] = []
    dups: dict[tuple[object, ...], int] = {}
    for row in block.rows:
        key = tuple(row[i] for i in idx)
        if key in seen:
            dups[key] = dups.get(key, 1) + 1
        seen.add(key)
    for key, count in sorted(dups.items(), key=lambda kv: str(kv[0])):
        report.append(f"{block.table} duplikat {key_cols}={key} ({count}x)")
    return report


def chunked(seq: list[list[object]], size: int):
    for start in range(0, len(seq), size):
        yield start, seq[start : start + size]


def render_sql(blocks: dict[str, InsertBlock], schema: str, chunk: int) -> str:
    out: list[str] = []
    out.append("-- =====================================================================")
    out.append("-- Generated by TASKS/db_import/mysql_dump_to_pg.py")
    out.append("-- Sumber : dump MySQL HeidiSQL (openlab.grup / openlab.test / openlab.test_grup)")
    out.append(f"-- Target : PostgreSQL schema {schema} (tabel lis.grup / lis.test / lis.test_grup)")
    out.append("-- Sifat  : idempotent upsert; test_grup di-replace per kode")
    out.append("-- =====================================================================")
    out.append("")
    out.append("BEGIN;")
    out.append("SET LOCAL client_encoding = 'UTF8';")
    out.append("")

    grup = blocks.get("grup")
    if grup:
        cols = ", ".join(grup.columns)
        out.append(f"-- grup: {len(grup.rows)} baris (upsert per id)")
        for _, part in chunked(grup.rows, chunk):
            values = ",\n  ".join("(" + ", ".join(pg_literal(v) for v in row) + ")" for row in part)
            out.append(f"INSERT INTO {schema}.grup ({cols}) VALUES\n  {values}")
            updates = ", ".join(f"{c} = EXCLUDED.{c}" for c in grup.columns if c != "id")
            out.append(f"ON CONFLICT (id) DO UPDATE SET {updates};")
            out.append("")
        out.append(
            f"SELECT setval(pg_get_serial_sequence('{schema}.grup', 'id'), "
            f"GREATEST((SELECT last_value FROM pg_sequences WHERE schemaname = '{schema}' "
            f"AND sequencename = 'grup_id_seq'), (SELECT MAX(id) FROM {schema}.grup)));"
        )
        out.append("")

    test = blocks.get("test")
    if test:
        cols = ", ".join(test.columns)
        updates = ",\n    ".join(f"{c} = EXCLUDED.{c}" for c in test.columns if c != "id")
        out.append(f"-- test: {len(test.rows)} baris (upsert per id)")
        for _, part in chunked(test.rows, chunk):
            values = ",\n  ".join("(" + ", ".join(pg_literal(v) for v in row) + ")" for row in part)
            out.append(f"INSERT INTO {schema}.test ({cols}) VALUES\n  {values}")
            out.append(f"ON CONFLICT (id) DO UPDATE SET\n    {updates};")
            out.append("")

    tg = blocks.get("test_grup")
    if tg:
        deduped: list[list[object]] = []
        seen: set[tuple[object, ...]] = set()
        for row in tg.rows:
            key = (row[0], row[1])
            if key in seen:
                continue
            seen.add(key)
            deduped.append(row)
        kode_idx = tg.columns.index("kode")
        kodes = sorted({str(row[kode_idx]) for row in deduped})
        out.append(f"-- test_grup: {len(deduped)} pasangan (replace per kode, tanpa PK di PG)")
        for start in range(0, len(kodes), chunk):
            slice_ = kodes[start : start + chunk]
            out.append(
                f"DELETE FROM {schema}.test_grup WHERE kode IN ("
                + ", ".join(pg_literal(k) for k in slice_)
                + ");"
            )
        out.append("")
        cols = ", ".join(tg.columns)
        for _, part in chunked(deduped, chunk):
            values = ",\n  ".join("(" + ", ".join(pg_literal(v) for v in row) + ")" for row in part)
            out.append(f"INSERT INTO {schema}.test_grup ({cols}) VALUES\n  {values};")
            out.append("")

    out.append("-- Ringkasan dampak (jalankan setelah COMMIT untuk verifikasi):")
    out.append("--   SELECT COUNT(*) FROM lis.grup;")
    out.append("--   SELECT COUNT(*) FROM lis.test;")
    out.append("--   SELECT COUNT(*) FROM lis.test_grup;")
    out.append("")
    out.append("COMMIT;")
    out.append("")
    return "\n".join(out)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("dump", type=Path, help="File dump MySQL HeidiSQL")
    ap.add_argument("--out", type=Path, default=None, help="Output SQL (default: <dump>_pg.sql)")
    ap.add_argument("--schema", default="lis", help="Schema target PostgreSQL (default: lis)")
    ap.add_argument("--chunk", type=int, default=500, help="Baris per statement (default: 500)")
    args = ap.parse_args(argv)

    text = read_text(args.dump)
    blocks_list = parse_insert_blocks(text)
    blocks: dict[str, InsertBlock] = {}
    for b in blocks_list:
        if b.table not in SUPPORTED_TABLES:
            raise DumpParseError(f"Tabel tak didukung: {b.table!r}")
        if b.table in blocks:
            raise DumpParseError(f"Tabel {b.table!r} muncul lebih dari sekali")
        blocks[b.table] = b

    problems: list[str] = []
    for b in blocks.values():
        validate(b, problems)
        if b.table == "test_grup":
            problems.extend(key_duplicates(b, ["kode", "grup_id"]))
        else:
            problems.extend(key_duplicates(b, ["id"]))

    print("=== Ringkasan dump ===")
    for name, b in blocks.items():
        print(f"  {name}: {len(b.rows)} baris, {len(b.columns)} kolom")
    if problems:
        print("=== Masalah data ===")
        for p in problems:
            print(f"  ! {p}")
    else:
        print("Tidak ada masalah panjang kolom/duplikat.")

    out_path = args.out or args.dump.with_name(args.dump.stem + "_pg.sql")
    out_path.write_text(render_sql(blocks, args.schema, args.chunk), encoding="utf-8", newline="\n")
    print(f"OK: {out_path}")
    return 0 if not problems else 0


if __name__ == "__main__":
    raise SystemExit(main())
