@echo off
rem Puts the game server live on Cloudflare, and updates it on later runs:
rem   deploy-cloudflare.bat
rem The first run logs in to Cloudflare in the browser and asks for the names shown on the
rem privacy policy. Details in deploy-cloudflare.ps1.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0deploy-cloudflare.ps1"
echo.
pause
