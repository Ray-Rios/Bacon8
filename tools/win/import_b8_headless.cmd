@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's garments re-imported headless (2026-12-04; Scripts\import_b8_headless.py): no GPU, so the card can't
rem fill and crash the editor. Run with the Unreal editor CLOSED and after an art build. The commandlet's own output:
rem C:\Bacon8\tmp\import_b8_headless.log; progress lines in Saved\Logs\RaysSpaceSim.log ("[import_b8] ...").
set U=C:\Bacon8\plugins\rays_space_sim\unreal
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\import_b8_headless.py" -nullrhi -unattended -nosplash -stdout > C:\Bacon8\tmp\import_b8_headless.log 2>&1
set RC=%errorlevel%
rem CPU access for the packaged game, a process a body (b8_cpu_access.log): in this one process it took over 42 GB
if "%RC%"=="0" (call "%~dp0b8_cpu_access.cmd" & if errorlevel 1 set RC=2)
rem a garment whose file has a new material keeps an empty slot for it (the engine's checkerboard) until this has run (missed on 2026-12-28)
if "%RC%"=="0" call "%~dp0fill_empty_slots_headless.cmd"
echo EXIT %RC% >> C:\Bacon8\tmp\import_b8_headless.log
