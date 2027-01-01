@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim: CPU access on every building piece, prop, tree and bush (Scripts\b8_build_cpu_access.py), so that smashing one leaves its bits
rem in the packaged game. Editor CLOSED. After an import of new pieces. Log C:\Bacon8\tmp\build_cpu_access.log; "EXIT 0" at its end when done.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
set LOG=C:\Bacon8\tmp\build_cpu_access.log
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. & echo Close the Unreal editor first. > %LOG% & exit /b 1)
"%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\b8_build_cpu_access.py" -nullrhi -unattended -nosplash -stdout > %LOG% 2>&1
set RC=1
%SystemRoot%\System32\find.exe "[b8_build_cpu_access] DONE" "%U%\Saved\Logs\RaysSpaceSim.log" > nul && set RC=0
echo EXIT %RC% >> %LOG%
exit /b %RC%
