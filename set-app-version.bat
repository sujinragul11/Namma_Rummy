@echo off
rem Tells the apps already on phones that a new version is out, so they show "Update available"
rem when they start. Run it once Google Play shows the new version (not before: the Update
rem button would open a store page without it):
rem   set-app-version.bat 1.0.8                    1.0.8 is out; older ones may still play
rem   set-app-version.bat 1.0.8 --minimum 1.0.8    older ones must update before they can play
rem   set-app-version.bat 1.0.8 --minimum none     no version has to update any more
rem   set-app-version.bat                          shows what is announced now
rem Details in set-app-version.ps1.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0set-app-version.ps1" %*
echo.
pause
