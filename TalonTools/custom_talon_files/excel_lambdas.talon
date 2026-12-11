app.exe: EXCEL.EXE
--
# Custom functions (named LAMBDAs) from excel_commands/excel_lambdas.txt.
# Adds them to the active workbook; the file stays .xlsx and works for anyone who opens it.
add custom functions:
    user.system_command_nb('powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:/Code/Brads-tools/TalonTools/excel_commands/add_excel_lambdas.ps1"')
