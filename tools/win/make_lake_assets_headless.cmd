@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's lake materials made headless (2026-12-05; Scripts\make_lake_assets.py): the ripple normal map,
rem M_B8_LakeWater, M_B8_LakePuff, M_B8_Underwater in /Game/Bacon8/Lake. Run with the Unreal editor CLOSED, after
rem "python Scripts\make_water_normal.py". Output: C:\Bacon8\tmp\make_lake_assets_headless.log.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\make_lake_assets.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\make_lake_assets_headless.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\make_lake_assets_headless.log
