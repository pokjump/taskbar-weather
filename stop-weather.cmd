@echo off
taskkill /f /im TaskbarWeather.exe >nul 2>&1
powershell.exe -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" | Where-Object { $_.CommandLine -like '*TaskbarWeather.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"
