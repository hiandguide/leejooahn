@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo.
echo   Deploy to GitHub (hiandguide/leejooahn)
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0_deploy.ps1"
echo.
echo   ---- finished ----
pause
