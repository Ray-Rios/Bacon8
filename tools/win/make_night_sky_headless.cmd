@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's planet Holo-sim sky made headless (2026-12-10; Scripts\make_night_sky.py, Scripts\b8_night_sky.hlsl):
rem M_B8NightSky in /Game/Bacon8/Sky. Run with the Unreal editor CLOSED. Output: C:\Bacon8\tmp\make_night_sky_headless.log.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\make_night_sky.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\make_night_sky_headless.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\make_night_sky_headless.log
