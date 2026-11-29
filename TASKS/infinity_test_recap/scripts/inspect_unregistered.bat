@echo off
setlocal
cd /d "%~dp0.."
uv run infinity-test-recap inspect-unregistered %*
