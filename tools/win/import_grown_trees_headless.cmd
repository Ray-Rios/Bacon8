@echo off
call "%~dp0paths.cmd"
rem The grown trees into RaysSpaceSim, in place of the cut-out ones (Scripts\import_grown_trees.py, 2026-12-07). Editor CLOSED.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. > C:\Bacon8\tmp\import_grown_trees.log & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\import_grown_trees.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\import_grown_trees.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\import_grown_trees.log
