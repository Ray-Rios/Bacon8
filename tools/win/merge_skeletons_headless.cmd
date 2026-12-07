@echo off
call "%~dp0paths.cmd"
rem Each body's skeleton saved with every bone its garments and hair need (2026-12-06; Scripts\b8_merge_skeletons.py: the
rem capes' and robes' cloth bones). Run with the Unreal editor CLOSED, after any body import. Output: C:\Bacon8\tmp\merge_skeletons.log.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. > C:\Bacon8\tmp\merge_skeletons.log & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\b8_merge_skeletons.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\merge_skeletons.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\merge_skeletons.log
