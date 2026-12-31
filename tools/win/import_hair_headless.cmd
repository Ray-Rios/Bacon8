@echo off
call "%~dp0paths.cmd"
rem Hair styles re-imported headless (2026-12-25; Scripts\import_hair_headless.py), then put on the hair masters.
rem import_hair_headless.cmd: every body, only the styles whose file is newer than what the game has (2026-12-30).
rem import_hair_headless.cmd <Body> ["<regular expression over the style names>"]: that body, every style without one.
rem Run with the Unreal editor CLOSED and after an art build.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. > C:\Bacon8\tmp\import_hair_headless.log & exit /b 1)
set "B8_BODY=%~1"
set "B8_HAIR=%~2"
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\import_hair_headless.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\import_hair_headless.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\import_hair_headless.log
