@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath powershell.exe -Verb RunAs -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File','%~dp0Install-ClockCap.ps1') -Wait"
echo.
echo Done. Log: %ProgramData%\AfterburnerCap\install.log
pause
