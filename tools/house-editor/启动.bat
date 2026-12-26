@echo off
rem ==========================================================
rem  Launch the house builder ("Long Night - house editor").
rem  Click this file to open the editor.
rem
rem  This .bat is deliberately ASCII-only. See godot_demo\
rem  launch.bat for the full story about the trailing-backslash
rem  trap with %~dp0 -- it bites here too.
rem
rem  If Godot moved (auto-update / reinstall), edit GODOT= below.
rem ==========================================================
setlocal

set "GODOT=%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64.exe"

set "DIR=%~dp0"
set "LAST=%DIR:~-1%"
if "%LAST%"=="\" set "DIR=%DIR:~0,-1%"

if not exist "%GODOT%" (
  echo.
  echo  [X] Godot not found:
  echo      %GODOT%
  echo  It may have been updated or moved. Edit the GODOT= line above.
  echo.
  pause
  exit /b 1
)

if not exist "%DIR%\project.godot" (
  echo.
  echo  [X] project.godot not found.
  echo      Looking in: %DIR%
  echo  Keep this .bat inside the house-editor folder.
  echo.
  pause
  exit /b 1
)

cd /d "%DIR%"
echo  Launching from: %DIR%
start "" "%GODOT%" --path "%DIR%"
exit /b 0
