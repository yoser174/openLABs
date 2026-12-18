@echo off
rem Daftarkan sync harian 02:30 via Task Scheduler (SYSTEM). Jalankan sebagai Administrator.
schtasks /Create /TN "OpenLab SIMRS Master Sync" /SC DAILY /ST 02:30 /RU SYSTEM /RL HIGHEST /TR "\"%~dp0simrs-master-sync.exe\" sync" /F
