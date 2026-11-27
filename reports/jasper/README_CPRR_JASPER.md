# Panduan Deploy Template JasperReports CPRR (`laporan_cprr_infinity.jrxml`)

Template [laporan_cprr_infinity.jrxml](laporan_cprr_infinity.jrxml) disiapkan untuk dipanggil langsung oleh menu **Reports → Laporan CPRR Infinity** (`UnitRepCprrInfinity`) melalui [UnitReportJasper.pas](../../utils/UnitReportJasper.pas).

## 1. Upload ke JasperReports Server
1. Buka JasperReports Server (`JasperUrl` di `OpenLab.ini`, mis. `http://localhost:8080/jasperserver`).
2. Masuk ke folder `/reports/OPENLAB/` (sesuai `JasperReportFolder` di `OpenLab.ini`).
3. Buat **JasperReport** baru dengan:
   - **Name / Resource ID:** `laporan_cprr_infinity`
   - **Main JRXML:** upload file `reports/jasper/laporan_cprr_infinity.jrxml`
   - **Data Source:** arahkan ke Data Source PostgreSQL `openlab` (user `lis_app`, port `5433`, schema `lis`).

## 2. Tambahkan Input Controls (Parameter)
Sesuai konvensi `UnitJasper.pas` untuk folder `/reports/OPENLAB/`, tambahkan **5 Input Control** bertipe **Single Value (Text)**:
1. `PARAM1` — Periode `YYYYMM` (wajib, mis. `202611`)
2. `PARAM2` — Filter Reagen (opsional, kosongkan untuk semua reagen)
3. `PARAM3` — Filter Status Rekonsiliasi (opsional, mis. `MATCHED`, `ORDER_MISMATCH`, `UNMAPPED_TEST`, `NO_SIMRS_ORDER`, atau kosongkan untuk semua)
4. `PARAM4` — Filter Group Instrument / Vendor (`group_code`, mis. `KIMIA_IMUN`, `__UNGROUPED__`, atau kosongkan untuk semua)
5. `PARAM5` — Filter Alat (`instrument_id`, `__MANUAL__`, atau kosongkan untuk semua)

*(Catatan: pastikan di JasperReports Server setiap Input Control dicentang "Visible" atau tidak mewajibkan nilai non-kosong untuk `PARAM2` s.d. `PARAM5`.)*

## 3. Pengujian Langsung via REST (Opsional)
```text
GET http://<host>:8080/jasperserver/rest_v2/reports/reports/OPENLAB/laporan_cprr_infinity.pdf?PARAM1=202611
```
Atau langsung dari OpenLABs melalui menu **Reports → Laporan CPRR Infinity**:
- **Preview PDF (Jasper)** -> menampilkan PDF di tab preview.
- **Excel (Jasper)** -> mengunduh `.xlsx` langsung dari JasperReports Server.
- **Export CSV** -> tetap tersedia secara instan langsung dari PostgreSQL walaupun JasperReports Server sedang offline.
