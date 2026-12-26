@echo off
rem ==========================================================
rem  Launch "Long Night" - top-down survival shooter.
rem  Click this file to play.
rem
rem  This .bat is deliberately ASCII-only, and there is a trap
rem  in it that is worth spelling out:
rem
rem    %~dp0 ALWAYS ends with a backslash. Passing it as
rem        --path "%~dp0"
rem    gives Godot the argument  "D:\...\godot_demo\"  and that
rem    trailing backslash ESCAPES the closing quote. Godot gets
rem    a malformed path, cannot find project.godot, and exits
rem    with code 1. To the user this looks like a flash/crash
rem    on double-click.
rem
rem  Fix: strip the trailing backslash before quoting.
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
  echo  Keep this .bat inside the godot_demo folder.
  echo.
  pause
  exit /b 1
)

cd /d "%DIR%"
echo  Launching from: %DIR%
start "" "%GODOT%" --path "%DIR%"
exit /b 0
