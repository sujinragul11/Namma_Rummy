@echo off
rem The New Year 2027 demo, on this PC, with no game server needed:
rem   1. how the 50,000 New Year coins are credited, on a throwaway database made just for
rem      this (never your real one; it is deleted again at the end);
rem   2. the New Year loading screen and the gift box in a window, over and over, with
rem      sound. Close the window to stop.
rem Nothing here changes the live game.
rem
rem If Godot is somewhere else on your PC, change the next line.
set "GODOT=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"

cd /d "%~dp0"

if not exist "%GODOT%" (
  echo Godot was not found here:
  echo   %GODOT%
  echo Open new-year-demo.bat in a text editor and correct the GODOT line.
  pause
  exit /b 1
)

echo === How the New Year coins are credited (throwaway test database) ===
echo.
pushd backend
node tests\festival-gift.js
popd
echo.
echo === The New Year loading screen and gift box: close the window to stop ===
start "" "%GODOT%" --path godot res://tests/new_year_preview.tscn -- --profile=newyear --loop
pause
