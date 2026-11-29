# Panduan Deploy Template JasperReports Tarikan Data Bulanan (`laporan_tarikan_data_bulanan.jrxml`)

Template [laporan_tarikan_data_bulanan.jrxml](laporan_tarikan_data_bulanan.jrxml) dipakai oleh menu
**Reports → Tarikan Data Bulanan** (`UnitRepTarikanDataBulanan`) untuk tombol **PDF** (preview di tab
"Preview PDF") dan **Excel** (unduh `.xlsx`). Tombol **Export CSV** berjalan langsung dari PostgreSQL
(seluruh baris sesuai filter) walau JasperReports Server offline.

## 1. Prasyarat
- Objek SQL dari migrasi [db/migrations/0034_tarikan_data_bulanan.sql](../../db/migrations/0034_tarikan_data_bulanan.sql):
  `lis.fn_tarikan_summary`, `lis.fn_tarikan_detail`, `lis.fn_tarikan_doctor_options`, dan index
  `lis.idx_tlyn_hsl_lab_tarikan`.
- Data Source Jasper `OPENLAB` (`/datasources/OPENLAB`) menunjuk database yang berisi schema `lis`.
- `OpenLab.ini` bagian `[Settings]`: `JasperUrl=http://<host>:8080/jasperserver`, `JasperUser`,
  `JasperPassword`, `JasperMode=rest`, `JasperReportFolder=/reports/OPENLAB/`.

## 2. Deploy via Jaspersoft UI
1. Masuk JasperReports Server, buka folder `/reports/OPENLAB/`.
2. Buat **JasperReport** baru:
   - **Name / Resource ID:** `laporan_tarikan_data_bulanan`
   - **Main JRXML:** upload `reports/jasper/laporan_tarikan_data_bulanan.jrxml`
   - **Data Source:** `/datasources/OPENLAB`
3. Tidak perlu Input Control; parameter dikirim sebagai query string oleh aplikasi.

## 3. Deploy via REST
```bash
# 3a. Upload file JRXML (media type WAJIB application/jrxml)
curl -u "$JASPER_USER:$JASPER_PASS" -X PUT \
  "http://127.0.0.1:8080/jasperserver/rest_v2/resources/reports/OPENLAB/tdb_files/main_jrxml" \
  -H "Content-Type: application/jrxml" -H "Accept: application/json" \
  --data-binary @reports/jasper/laporan_tarikan_data_bulanan.jrxml

# 3b. Buat report unit yang mereferensikan file di 3a
curl -u "$JASPER_USER:$JASPER_PASS" -X PUT \
  "http://127.0.0.1:8080/jasperserver/rest_v2/resources/reports/OPENLAB/laporan_tarikan_data_bulanan" \
  -H "Content-Type: application/repository.reportUnit+xml" -H "Accept: application/json" \
  --data-binary '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><reportUnit><label>Tarikan Data Bulanan</label><dataSourceReference><uri>/datasources/OPENLAB</uri><version>0</version></dataSourceReference><jrxmlFileReference><uri>/reports/OPENLAB/tdb_files/main_jrxml</uri><version>0</version></jrxmlFileReference></reportUnit>'
```
Catatan operasional (sama dengan template Kinerja Dokter):
- Jangan `DELETE` lalu membuat ulang file JRXML pada URI yang sama dalam sesi server yang sama
  (cache Hibernate dapat menolak dengan `resource does not exist`). Untuk mengganti isi template,
  cukup `PUT` ulang ke URI file yang sama.
- Media type `application/file`/`application/xml` membuat report unit ditolak (`incompatible.file.type`).
- Skema JRXML JRS 8: warna hanya di `reportElement`/`style`; urutan section
  `... <columnFooter> <pageFooter> <summary> <noData>`.

## 4. Pemetaan Parameter
`UnitRepTarikanDataBulanan.JasperPayload` mengirim `{"reportExecReqParams": {...}}`; jalur REST
memetakan field ke query string `PARAM1..PARAM6`:

| Param | Isi | Contoh |
|---|---|---|
| PARAM1 | Tanggal awal (`yyyy-mm-dd`) | `2021-11-01` |
| PARAM2 | Tanggal akhir **eksklusif** (`yyyy-mm-dd`) | `2021-12-01` |
| PARAM3 | Kode divisi (`PK`/`MK`, kosong = semua) | `PK` |
| PARAM4 | Nama dokter persis (kosong = semua) | `dr. Luci Liana, SpPK` |
| PARAM5 | Tidak dipakai (disediakan untuk kompatibilitas) | |
| PARAM6 | Tidak dipakai | |

Label periode memakai `PARAM2 - 1 day`. Laporan menampilkan KPI (total baris, pasien, tindakan,
dokter, hari, pembanding periode sebelumnya) dan rekap tren — harian bila rentang ≤ 31 hari,
bulanan bila lebih panjang. Detail baris lengkap ada di **Export CSV**.

## 5. Uji Cepat via REST
```text
GET http://<host>:8080/jasperserver/rest_v2/reports/reports/OPENLAB/laporan_tarikan_data_bulanan.pdf?PARAM1=2021-11-01&PARAM2=2021-12-01
GET http://<host>:8080/jasperserver/rest_v2/reports/reports/OPENLAB/laporan_tarikan_data_bulanan.xlsx?PARAM1=2021-11-01&PARAM2=2021-12-01
```
Hasil benar (dev, November 2021): **78.129 baris**, **8.626 pasien unik**, 214 tindakan,
13 dokter, 30 hari aktif, pembanding 72.391, PDF satu halaman.

## 6. Perilaku Tombol di Aplikasi
- **PDF**: `ExecuteJasperPost(..., jrmPdfOrHtmlUrlElsePath)` → URL cache dimuat di `urlPdf`
  (`TUniURLFrame`) pada tab **Preview PDF**.
- **Excel**: `ExecuteJasperPost(..., jrmForceFullPath)` → file `.xlsx` dikirim via
  `UniSession.SendFile` dengan nama `Tarikan_Data_<from>_<to>.xlsx`.
- **CSV**: seluruh baris (limit 500.000) sesuai filter, nama `Tarikan_Data_<from>_<to>.csv`.
- **Detail tab**: keyset pagination 500 baris/halaman memakai `fn_tarikan_detail`
  (tanpa OFFSET, konsisten cepat sampai halaman terakhir).