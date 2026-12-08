@echo off
call "%~dp0paths.cmd"
rem Diagnosis: which master each body and garment section draws with (Scripts\b8_diag_empty_slots.py), read-only.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. > C:\Bacon8\tmp\diag_empty_slots.log & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\b8_diag_empty_slots.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\diag_empty_slots.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\diag_empty_slots.log
