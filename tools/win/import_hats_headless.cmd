@echo off
call "%~dp0paths.cmd"
rem The Robin Hood hat into RaysSpaceSim (Scripts\import_hats.py, 2026-12-09): Scripts\bw_hat_export.mjs writes
rem SourceAssets\Bacon8\Weapons\B8_Hats.glb from Bacon World's crafted.ts first. Run with the Unreal editor CLOSED.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. > C:\Bacon8\tmp\import_hats.log & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\import_hats.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\import_hats.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\import_hats.log
