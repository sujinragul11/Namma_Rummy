@echo off
rem Shows the Pongal 2027 page on this PC, with no server and no login: the sunrise, the pot
rem boiling over, the kolam drawing itself, "HAPPY PONGAL 2027!", and then the card with the
rem 25,000 free coins as if the server had just given them.
rem Tap COLLECT, then LET'S PLAY. Afterwards press R (or tap) to watch it again; Esc closes.
rem
rem Add  wide  to see a tall phone's shape:   pongal-demo.bat wide
rem
rem If Godot is somewhere else on your PC, change the next line.
set "GODOT=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"

cd /d "%~dp0"

if not exist "%GODOT%" (
  echo Godot was not found here:
  echo   %GODOT%
  echo Open pongal-demo.bat in a text editor and correct the GODOT line.
  pause
  exit /b 1
)

set "SIZE=1280x720"
if /i "%~1"=="wide" set "SIZE=1600x720"

start "" "%GODOT%" --path godot --resolution %SIZE% res://tests/pongal_preview.tscn -- --profile=pongaldemo
