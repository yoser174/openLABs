@echo off
setlocal
cd /d "%~dp0.."
uv run openlab-backup check %*