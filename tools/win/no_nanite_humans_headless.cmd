@echo off
call "%~dp0paths.cmd"
rem The B8 humans' skeletal meshes off Nanite (Scripts\b8_no_nanite_humans.py, 2026-12-07). Editor CLOSED.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. > C:\Bacon8\tmp\no_nanite_humans.log & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\b8_no_nanite_humans.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\no_nanite_humans.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\no_nanite_humans.log
