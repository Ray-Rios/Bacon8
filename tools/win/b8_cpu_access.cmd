@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's human meshes given CPU access, headless (Scripts\b8_cpu_access_headless.py): b8_cpu_access.cmd [<Body> ...],
rem all six without one. A process a body: in one process the six took over 42 GB of memory. Run with the Unreal editor
rem CLOSED. The commandlets' own output: C:\Bacon8\tmp\b8_cpu_access.log, the script's lines in Saved\Logs\RaysSpaceSim.log; "EXIT 0" at its end when every body is done.
setlocal enabledelayedexpansion
set U=C:\Bacon8\plugins\rays_space_sim\unreal
set LOG=C:\Bacon8\tmp\b8_cpu_access.log
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & exit /b 1)
set BODIES=%*
if "%BODIES%"=="" set BODIES=Male Female Female_v2 Male_v2 Female_v3 Male_v3
echo start %time% > %LOG%
set BAD=0
for %%B in (%BODIES%) do (
  echo CPU access: %%B
  set B8_BODY=%%B
  "%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\b8_cpu_access_headless.py" -nullrhi -unattended -nosplash -stdout >> %LOG% 2>&1
  %SystemRoot%\System32\find.exe "[b8_cpu_access] DONE %%B:" "%U%\Saved\Logs\RaysSpaceSim.log" > nul || (echo NOT FINISHED: %%B, see %LOG% & echo NOT FINISHED %%B >> %LOG% & set BAD=1)
)
echo EXIT %BAD% %time% >> %LOG%
exit /b %BAD%
