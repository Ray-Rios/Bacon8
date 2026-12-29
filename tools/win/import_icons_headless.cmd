@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's item pictures imported headless (2026-12-05; Scripts\import_item_icons_headless.py): "import_icons_headless.cmd pond_perch",
rem "new" for those not imported yet or drawn anew since, or no names for every picture (slow). Run with the Unreal editor CLOSED.
rem Output: C:\Bacon8\tmp\import_icons_headless.log.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
set "B8_ICONS=%*"
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\import_item_icons_headless.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\import_icons_headless.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\import_icons_headless.log
