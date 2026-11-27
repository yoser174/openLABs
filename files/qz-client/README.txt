==============================================================================
Panduan Pemasangan Sertifikat QZ Tray Client untuk OpenLABs
==============================================================================

File ini berisi sertifikat PUBLIK (override.crt) untuk aplikasi OpenLABs agar
QZ Tray di PC client (mendukung QZ Tray versi 2.0.x, 2.1.x, maupun 2.2.x terbaru)
mengenali OpenLABs sebagai situs terpercaya tanpa peringatan "Untrusted Website".

Info Sertifikat:
- Subject    : CN=*.simpleflow.id (O=Flow Expert, OU=IT Dev)
- Masa Aktif : 2025-11-22 s/d 2057-05-17
- Thumbprint : 9379EBDF4AA73ED76D457980E8CB5081EBC2D72E

------------------------------------------------------------------------------
CARA 1 (DISARANKAN - OTOMATIS)
------------------------------------------------------------------------------
1. Install QZ Tray terlebih dahulu di PC client (jika belum ada).
2. Ekstrak folder paket ini (pastikan override.crt dan install_qz_cert.bat
   berada di folder yang sama).
3. Klik kanan "install_qz_cert.bat" -> pilih "Run as administrator".
4. Selesai. QZ Tray akan otomatis restart dengan sertifikat aktif.

(Opsional jika QZ Tray dipasang di folder custom, jalankan dari Command Prompt
Administrator: install_qz_cert.bat "D:\Folder\QZ Tray")

------------------------------------------------------------------------------
CARA 2 (MANUAL)
------------------------------------------------------------------------------
1. Tutup/Exit QZ Tray dari system tray Windows.
2. Salin "override.crt" ke folder instalasi QZ Tray, default:
     C:\Program Files\QZ Tray\override.crt
3. Pastikan di file "C:\Program Files\QZ Tray\qz-tray.properties" terdapat baris:
     authcert.override=C:/Program Files/QZ Tray/override.crt
   (Gunakan tanda "/" agar aman di file .properties Java.)
4. Jalankan ulang QZ Tray.

------------------------------------------------------------------------------
CARA 3 (SILENT INSTALL QZ TRAY + SERTIFIKAT SEKALIGUS)
------------------------------------------------------------------------------
Jika deploy ke banyak PC client dari Command Prompt Administrator:
  qz-tray-<versi>.exe /S /CERT="%~dp0override.crt"

------------------------------------------------------------------------------
VERIFIKASI DI BROWSER / OPENLABS
------------------------------------------------------------------------------
1. Buka OpenLABs dan klik cetak label/kuitansi.
2. Dialog QZ Tray akan muncul dengan label hijau/terpercaya:
     "*.simpleflow.id" / "Flow Expert" (bukan Untrusted/Unsigned).
3. Centang "Remember this decision" lalu klik "Allow" agar cetak berikutnya
   langsung berjalan otomatis tanpa popup.
