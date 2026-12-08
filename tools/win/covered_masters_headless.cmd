@echo off
call "%~dp0paths.cmd"
rem The covered masters made again, every covered instance onto them (Scripts\b8_covered_masters.py, 2026-12-08). Editor CLOSED.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. > C:\Bacon8\tmp\covered_masters.log & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\b8_covered_masters.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\covered_masters.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\covered_masters.log
