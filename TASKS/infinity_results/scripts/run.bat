@echo off
setlocal
cd /d "%~dp0.."
uv run infinity-results run %*
