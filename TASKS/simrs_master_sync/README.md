# simrs_master_sync

Rekap **read-only** data master dari SIMRS (`bridging_lis`) ke master milik
OpenLab:

| Sumber SIMRS | Master OpenLab | Nama |
|---|---|---|
| `registration.ward_id` + `ward_name` | `lis.mst_ruangan` | tersedia di SIMRS |
| `registration_mapping.service_unit_id` | `lis.mst_unit_lab` | tidak ada di SIMRS; dari mapping aplikasi |

Nama kanonik (`nm_ruangan` / `nm_unit`) dan `parent_kd_unit` ruangan **tidak
pernah ditimpa** oleh sync; sync hanya mengisinya bila masih NULL (mis. kode
baru yang kemudian ditambahkan ke mapping). Koreksi manual aman. Kolom statistik
(`jml_order`, `first_seen`, `last_seen`, `synced_at`) diperbarui setiap sync.

## Jaminan read-only ke SIMRS

- Engine SIMRS memaksa setiap session: `default_transaction_read_only=on`
  (plus `statement_timeout`).
- Hanya query `SELECT`/agregat yang dikirim ke SIMRS; target tulis hanya
  OpenLab (`lis.mst_ruangan`, `lis.mst_unit_lab`).

## Perintah

```bat
uv sync --group dev
uv run pytest -q

uv run simrs-master-sync check --connect
uv run simrs-master-sync init-db          # 0036 lalu 0037 (skema + hierarki)
uv run simrs-master-sync sync --dry-run
uv run simrs-master-sync sync             # atau --full untuk seluruh riwayat
uv run simrs-master-sync status
uv run simrs-master-sync inspect-unit 400143156   # analisa kode tanpa nama
```

`init-db` butuh user dengan hak CREATE pada schema `lis` (mis. `lis_owner`).
Bila skema + hierarki `parent_kd_unit` + seed sudah terpasang, perintah ini
berhenti dengan pesan OK tanpa menulis apa pun; user aplikasi (`lis_app`) cukup
menjalankan `sync`/`status`.

Konfigurasi lewat `.env` (prefix `MST_`), lihat `.env.example`.
`MST_RECAP_DAYS=0` berarti seluruh riwayat; default 365 hari agar ringan.

## Hierarki: ruangan adalah anak unit lab

SIMRS hanya menyimpan kode `service_unit_id` (mis. `460`); nama unit berasal
dari mapping aplikasi (`summarize.UNIT_NAMES`). Ruangan (`ward_id`) adalah
**anak** dari unit lab lewat `lis.mst_ruangan.parent_kd_unit`. Contoh: `451`
**IGD** adalah anak dari `460` **Lab 24 Jam**.

Induk setiap ruangan diturunkan dari data: unit yang paling banyak menangani
order ruangan tersebut (`registration_mapping.service_unit_id` vs
`registration.ward_id`), bukan dari daftar hardcode. Bila `parent_kd_unit`
sudah terisi (hasil sync sebelumnya atau koreksi manual), nilai itu tidak
ditimpa. Migration `0036` membuat tabel + seed unit, `0037` menambahkan kolom
`parent_kd_unit` (untuk DB yang sudah memakai 0036 lama), menghapus hierarki
unit-ke-unit yang keliru, dan menyemai `451 IGD -> 460`. Kode unit yang belum
ada di mapping tetap dimasukkan dengan `nm_unit = NULL` dan dicetak sebagai
`NEEDS REVIEW`; isi `nm_unit` manual di OpenLab setelahnya.
`status` menampilkan jumlah ruangan anak per unit plus jumlah ruangan tanpa
induk.

## Analisa kode unit

`inspect-unit <kode>` (alias `analyze-unit`) menjalankan query read-only ke
SIMRS untuk satu `service_unit_id`: total order dalam window, distribusi
`registration.service_unit_id` + `ward_id/ward_name`, tindakan & dokter
teratas, penjamin, tren bulanan, plus status baris di `lis.mst_unit_lab`.
Opsi `--days 0` = seluruh riwayat, `--limit` untuk jumlah baris distribusi.
Perintah ini tidak menulis apa pun.

## Build portable

```bat
build_portable.bat
```

Menghasilkan `dist\simrs-master-sync-portable\` + `.zip` (onefile) berisi exe,
`.env.example`, migration 0036 + 0037, dan bat helper (check/init_db/sync/status,
install_task).
