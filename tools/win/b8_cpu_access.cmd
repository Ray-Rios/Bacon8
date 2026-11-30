@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's human meshes given CPU access, headless (2026-11-29; Scripts\b8_cpu_access_headless.py). Run with
rem the Unreal editor CLOSED and after a successful build. The commandlet's own output: C:\Bacon8\tmp\b8_cpu_access.log;
rem the script's progress lines go to Unreal's log, Saved\Logs\RaysSpaceSim.log ("[b8_cpu_access] N meshes").
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & pause & exit /b 1)
echo Giving ~700 body and garment meshes CPU access. This takes about 6 minutes and prints nothing until it is done.
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\b8_cpu_access_headless.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\b8_cpu_access.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\b8_cpu_access.log
findstr /C:"[b8_cpu_access] DONE" "%U%\Saved\Logs\RaysSpaceSim.log" || echo It did not finish: see %U%\Saved\Logs\RaysSpaceSim.log
pause
