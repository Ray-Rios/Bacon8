@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's weapons imported headless (2026-12-27; Scripts\import_arsenal_headless.py): "import_weapons_headless.cmd melee"
rem for the swords, axes, staves, shields and tools, "arsenal" for the guns, knives and flails, "relics" for the bosses' relics and the weapons' effects' two
rem materials (Scripts\make_weapon_fx.py), or no name for all three.
rem Run with the Unreal editor CLOSED and after an art build. Output: C:\Bacon8\tmp\import_weapons_headless.log.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
set "B8_WEAPONS=%*"
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\import_arsenal_headless.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\import_weapons_headless.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\import_weapons_headless.log
