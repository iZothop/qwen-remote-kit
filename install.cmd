@echo off
chcp 65001 >nul
cd /d "%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
set ERR=%ERRORLEVEL%
echo.
if not "%ERR%"=="0" echo Установка завершилась с ошибкой (код %ERR%).
pause
exit /b %ERR%
