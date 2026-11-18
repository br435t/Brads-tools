@echo off
rem Hands off to the VBS launcher, which starts PowerShell with no visible window.
start "" wscript.exe "%~dp0Start-CapsLockIndicator.vbs"
exit
