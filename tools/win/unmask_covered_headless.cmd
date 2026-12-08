@echo off
call "%~dp0paths.cmd"
rem Instances on M_GLTF_B8_Covered stop overriding its blend mode to opaque (2026-12-07; Scripts\b8_unmask_covered.py). Editor CLOSED.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. > C:\Bacon8\tmp\unmask_covered.log & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\b8_unmask_covered.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\unmask_covered.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\unmask_covered.log
