# Panduan Deploy Template JasperReports Kinerja Dokter (`laporan_kinerja_dokter.jrxml`)

Template [laporan_kinerja_dokter.jrxml](laporan_kinerja_dokter.jrxml) dipakai oleh menu **Reports → Laporan Kinerja Dokter** (`UnitRepKinerjaDokter`) untuk tombol **PDF** (preview di tab "Preview PDF") dan **Excel** (unduh `.xlsx`). Tombol **Export CSV** tetap jalan langsung dari PostgreSQL walaupun JasperReports Server offline.

## 1. Prasyarat
- Butuh objek SQL dari migrasi [db/migrations/0032_kinerja_dokter_report.sql](../../db/migrations/0032_kinerja_dokter_report.sql):
  `lis.fn_kinerja_kpi`, `lis.fn_kinerja_by_doctor`, dan view `lis.v_kinerja_validasi`.
- Data Source Jasper `OPENLAB` (`/datasources/OPENLAB`) harus menunjuk database yang berisi schema `lis` tersebut.
- `OpenLab.ini` bagian `[Settings]`: `JasperUrl=http://<host>:8080/jasperserver`, `JasperUser`, `JasperPassword`, `JasperMode=rest`, `JasperReportFolder=/reports/OPENLAB/`.

## 2. Upload via Jaspersoft UI
1. Masuk JasperReports Server, buka folder `/reports/OPENLAB/`.
2. Buat **JasperReport** baru:
   - **Name / Resource ID:** `laporan_kinerja_dokter`
   - **Main JRXML:** upload `reports/jasper/laporan_kinerja_dokter.jrxml`
   - **Data Source:** `/datasources/OPENLAB`
3. Tidak perlu Input Control; parameter dikirim sebagai query string oleh aplikasi.

## 3. Deploy via REST (opsional, tanpa UI)
```bash
# 3a. Upload file JRXML (tipe media WAJIB application/jrxml agar tersimpan sebagai FileResource)
curl -u "$JASPER_USER:$JASPER_PASS" -X PUT \
  "http://127.0.0.1:8080/jasperserver/rest_v2/resources/reports/OPENLAB/kdok_files/main_jrxml" \
  -H "Content-Type: application/jrxml" -H "Accept: application/json" \
  --data-binary @reports/jasper/laporan_kinerja_dokter.jrxml

# 3b. Buat report unit yang mereferensikan file di 3a
curl -u "$JASPER_USER:$JASPER_PASS" -X PUT \
  "http://127.0.0.1:8080/jasperserver/rest_v2/resources/reports/OPENLAB/laporan_kinerja_dokter" \
  -H "Content-Type: application/repository.reportUnit+xml" -H "Accept: application/json" \
  --data-binary '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><reportUnit><label>Laporan Kinerja Dokter</label><dataSourceReference><uri>/datasources/OPENLAB</uri><version>0</version></dataSourceReference><jrxmlFileReference><uri>/reports/OPENLAB/kdok_files/main_jrxml</uri><version>0</version></jrxmlFileReference></reportUnit>'
```
Catatan operasional:
- Jangan `DELETE` lalu membuat ulang file JRXML pada URI yang sama dalam sesi server yang sama; validasi report unit bisa gagal `resource does not exist` karena cache Hibernate. Jika perlu mengganti isi template, cukup `PUT` ulang ke URI file yang sama (update di tempat).
- Media type `application/file` atau `application/xml` membuat resource bertipe bukan `jrxml` sehingga report unit ditolak (`incompatible.file.type`).
- Skema JRXML JRS 8 (JasperReports 6.18): atribut warna (`forecolor`/`backcolor`) hanya boleh di `reportElement` atau `style`, **bukan** di `font`/`textElement`; urutan section wajib `... <columnFooter> <pageFooter> <summary> <noData>`.

## 4. Pemetaan Parameter
`UnitRepKinerjaDokter.JasperPayload` mengirim payload `{"reportExecReqParams": {...}}`; jalur REST memetakan field ke query string `PARAM1..PARAM6`:

| Param | Isi | Contoh |
|---|---|---|
| PARAM1 | Tanggal awal (`yyyy-mm-dd`) | `2021-03-01` |
| PARAM2 | Tanggal akhir **eksklusif** (`yyyy-mm-dd`) | `2021-04-01` |
| PARAM3 | Kode divisi (`PK`/`MK`, kosong = semua) | `PK` |
| PARAM4 | Nama dokter persis (kosong = semua) | `dr. Luci Liana, SpPK` |
| PARAM5 | Ambang tepat waktu (menit) | `60` |
| PARAM6 | Tidak dipakai | |

Label periode di laporan memakai `PARAM2 - 1 day`, jadi untuk Maret isi `PARAM1=2021-03-01`, `PARAM2=2021-04-01`.

## 5. Uji Cepat via REST
```text
GET http://<host>:8080/jasperserver/rest_v2/reports/reports/OPENLAB/laporan_kinerja_dokter.pdf?PARAM1=2021-03-01&PARAM2=2021-04-01&PARAM5=60
GET http://<host>:8080/jasperserver/rest_v2/reports/reports/OPENLAB/laporan_kinerja_dokter.xlsx?PARAM1=2021-03-01&PARAM2=2021-04-01&PARAM5=60
```
Hasil yang benar (data dev saat README dibuat): total 74.888 validasi, 36 dokter aktif, dua halaman PDF.

## 6. Perilaku Tombol di Aplikasi
- **PDF**: `ExecuteJasperPost(..., jrmPdfOrHtmlUrlElsePath)` → JRS dirender, file disimpan cache uniGUI, URL cache dimuat di `urlPdf` (`TUniURLFrame`) pada tab **Preview PDF**.
- **Excel**: `ExecuteJasperPost(..., jrmForceFullPath)` → file `.xlsx` diunduh ke cache server lalu dikirim ke browser via `UniSession.SendFile` dengan nama `Kinerja_Dokter_<from>_<to>.xlsx`.
- Jika gagal: muncul pesan berisi petunjuk (mis. template belum terpasang, atau gunakan **Export CSV**).