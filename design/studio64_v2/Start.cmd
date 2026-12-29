@echo off
cd /d "%~dp0"
python -B -X utf8 "%~dp0serve.py" --open
