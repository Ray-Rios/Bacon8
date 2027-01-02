@echo off
call "%~dp0paths.cmd"
rem The ground of RaysSpaceSim's Holo-sims on a zone's land (2027-01-02; Scripts\make_land_material.py): M_B8_Land in
rem /Game/Bacon8/Land. Run with the Unreal editor CLOSED. Output: C:\Bacon8\tmp\make_land_material_headless.log.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\make_land_material.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\make_land_material_headless.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\make_land_material_headless.log
findstr /C:"[make_land_material] made" C:\Bacon8\tmp\make_land_material_headless.log
if errorlevel 1 (echo Not made: see C:\Bacon8\tmp\make_land_material_headless.log & exit /b 1)
