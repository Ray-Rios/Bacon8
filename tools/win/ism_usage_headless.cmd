@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim: the Instanced Static Meshes usage on every material under /Game/Bacon8/Build (2026-12-11,
rem Scripts\b8_ism_usage.py: Sherwood Forest's trees drew in the grey default). Run with the Unreal editor CLOSED.
rem Output: C:\Bacon8\tmp\ism_usage_headless.log.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\b8_ism_usage.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\ism_usage_headless.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\ism_usage_headless.log
