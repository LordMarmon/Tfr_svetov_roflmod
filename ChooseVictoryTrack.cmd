@echo off
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -STA -File "%~dp0Install.ps1" -ChooseVictoryTrack
if errorlevel 1 pause
