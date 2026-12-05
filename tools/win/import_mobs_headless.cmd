@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's creatures imported headless (2026-12-04; Scripts\import_mobs_headless.py): "import_mobs_headless.cmd Scorpion",
rem or no names for every mob in SourceAssets\Bacon8\Mobs. Run with the Unreal editor CLOSED and after an art build.
rem Output: C:\Bacon8\tmp\import_mobs_headless.log.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
set "B8_MOBS=%*"
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\import_mobs_headless.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\import_mobs_headless.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\import_mobs_headless.log
