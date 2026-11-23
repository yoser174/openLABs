@echo off
setlocal
cd /d "%~dp0.."
uv run hl7-bridge run --mode cancels
