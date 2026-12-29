@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim: the bodies' clips and montages re-imported headless (2026-12-28; Scripts\import_anims_headless.py):
rem import_anims_headless.cmd [<Body> ...], all six when none is named, one process a body. After an art build that changed the
rem animation packs, with the Unreal editor CLOSED. Ends EXIT 0, or names the body that didn't finish.
rem Output: C:\Bacon8\tmp\import_anims_headless.log.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
set LOG=C:\Bacon8\tmp\import_anims_headless.log
tasklist /FI "IMAGENAME eq UnrealEditor.exe" | find /I "UnrealEditor.exe" > nul
if not errorlevel 1 (echo Close the Unreal editor first. > %LOG% & exit /b 1)
set "BODIES=%*"
if "%BODIES%"=="" set "BODIES=Female_v2 Female Male Male_v2 Female_v3 Male_v3"
set BAD=0
echo start %date% %time% > %LOG%
for %%B in (%BODIES%) do (
  echo ---- %%B >> %LOG%
  set "B8_BODY=%%B"
  "%UE%\Engine\Binaries\Win64\UnrealEditor-Cmd.exe" "%U%\RaysSpaceSim.uproject" -run=pythonscript -script="%U%\Scripts\import_anims_headless.py" -nullrhi -unattended -nosplash -stdout >> %LOG% 2>&1
  if errorlevel 1 (echo %%B DID NOT FINISH >> %LOG% & set BAD=1)
)
echo EXIT %BAD% >> %LOG%
exit /b %BAD%
