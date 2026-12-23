@echo off
rem Shows the Christmas loading screen in a window, on its own and without a server: the app's
rem green start-up picture opens into the Christmas night, the bar loads, Santa flies across,
rem and it all starts again. Close the window to stop. The game itself does not show it yet.
rem   christmas-demo.bat         the usual phone shape (16:9)
rem   christmas-demo.bat wide    a tall phone's shape (20:9)
rem
rem If Godot is somewhere else on your PC, change the next line.
set "GODOT=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64.exe"

cd /d "%~dp0godot"

if not exist "%GODOT%" (
  echo Godot was not found here:
  echo   %GODOT%
  echo Open christmas-demo.bat in a text editor and correct the GODOT line.
  pause
  exit /b 1
)

set "SHAPE="
if /i "%~1"=="wide" set "SHAPE=--resolution 1600x720"
start "Christmas loading screen" "%GODOT%" --path . %SHAPE% res://tests/christmas_preview.tscn -- --profile=christmas --mute
