@echo off
call "%~dp0paths.cmd"
rem A human body re-imported headless (2026-12-10; Scripts\import_body_headless.py): the body, then its skeleton merged
rem with its garments' and hair's bones, the materials' fix-up, the covers and Nanite off. import_body_headless.cmd <Body>
rem (Female_v2, Female or Male). Run with the Unreal editor CLOSED and after an art build.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. > C:\Bacon8\tmp\import_body_headless.log & exit /b 1)
set B8_BODY=%1
if "%B8_BODY%"=="" set B8_BODY=Female_v2
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\import_body_headless.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\import_body_headless.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\import_body_headless.log
