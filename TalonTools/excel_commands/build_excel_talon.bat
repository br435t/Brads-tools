@echo off
cd /d "%~dp0"
python build_excel_talon.py --deploy
echo.
pause
