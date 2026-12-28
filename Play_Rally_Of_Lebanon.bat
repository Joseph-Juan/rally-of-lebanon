@echo off
setlocal EnableExtensions
title Rally of Lebanon — Launcher

set "GAME_DIR=%~dp0"
if "%GAME_DIR:~-1%"=="\" set "GAME_DIR=%GAME_DIR:~0,-1%"
set "GODOT_EXE="

for %%P in (
    "%GAME_DIR%\Godot_v4.8-stable_win64.exe"
    "%GAME_DIR%\..\Godot_v4.8-stable_win64.exe"
    "%USERPROFILE%\Downloads\Godot_v4.8-stable_win64.exe"
    "%USERPROFILE%\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64.exe"
    "%USERPROFILE%\Desktop\Godot_v4.8-stable_win64.exe"
    "%USERPROFILE%\Desktop\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64.exe"
) do (
    if not defined GODOT_EXE if exist "%%~P\*" (
        for /f "delims=" %%F in ('dir /b /a-d "%%~P\Godot*.exe" 2^>nul ^| findstr /v /i "console"') do (
            if not defined GODOT_EXE set "GODOT_EXE=%%~P\%%F"
        )
    ) else if not defined GODOT_EXE if exist "%%~P" (
        set "GODOT_EXE=%%~P"
    )
)

if not defined GODOT_EXE (
    for %%D in ("%USERPROFILE%\Downloads" "%USERPROFILE%\Desktop") do (
        if not defined GODOT_EXE if exist "%%~D" (
            for /f "delims=" %%F in ('dir /b /s /a-d "%%~D\Godot_v4.8*.exe" 2^>nul ^| findstr /v /i "console"') do (
                if not defined GODOT_EXE set "GODOT_EXE=%%F"
            )
        )
    )
)

if not defined GODOT_EXE (
    echo Could not find Godot_v4.8-stable_win64.exe automatically.
    echo Put Godot_v4.8-stable_win64.exe in your Downloads folder or next to this script.
    pause
    exit /b 1
)

if not exist "%GAME_DIR%\.godot" (
    echo First-time setup: importing 3D assets...
    "%GODOT_EXE%" --headless --editor --quit --path "%GAME_DIR%"
)

echo Launching Rally of Lebanon...
rem This 19-button pad shares Sony's USB IDs. Give SDL its exact device mapping before startup.
if not defined SDL_GAMECONTROLLERCONFIG set /p "SDL_GAMECONTROLLERCONFIG="<"%GAME_DIR%\data\controllers\guo_hua_windows.txt"
start "" "%GODOT_EXE%" --path "%GAME_DIR%"
exit /b 0
