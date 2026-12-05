@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's sounds imported headless (2026-12-05; Scripts\import_audio_headless.py): "import_audio_headless.cmd MobLaser MobBeamLoop",
rem or no names for every event in Saved\AudioImport (slow). Run with the Unreal editor CLOSED. Output: C:\Bacon8\tmp\import_audio_headless.log.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
set "B8_AUDIO_EVENTS=%*"
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\import_audio_headless.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\import_audio_headless.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\import_audio_headless.log
