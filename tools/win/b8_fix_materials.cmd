@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's humans' and creatures' materials put right, headless (2026-12-05; Scripts\b8_fix_materials_headless.py):
rem every body's skin and every garment onto the covered master (clothes hide what is under them), the creatures' materials
rem given the skeletal-mesh usage, CPU access on the human meshes. Run with the Unreal editor CLOSED, after a build.
rem Output: C:\Bacon8\tmp\b8_fix_materials.log (and "[b8_fix_materials]" lines in Saved\Logs\RaysSpaceSim.log).
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\b8_fix_materials_headless.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\b8_fix_materials.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\b8_fix_materials.log
