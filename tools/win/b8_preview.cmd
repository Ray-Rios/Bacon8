@echo off
call "%~dp0paths.cmd"
rem RaysSpaceSim's dev preview (Source\RSS\B8\B8Preview.h, 2026-12-07): a dressed figure on a floor, pictures, quit.
rem   b8_preview.cmd <scene> <body> <garments+joined+by+plus> <out-prefix> [fps] [flags: -B8ClothTrace -B8ClothDebug -B8CoversDump ...]
rem   scene: covers (standing, nine views) or run (a sprint, then the stop); body: Female_v2, Female or Male
rem   e.g. b8_preview.cmd covers Female_v2 uw_jw_starfire_top+ca_plate_draconic_chest C:\Bacon8\tmp\preview\chest
rem Pictures: <out-prefix>_<view>.png. Log: plugins\rays_space_sim\unreal\Saved\Logs\B8Preview.log. Runs beside an open editor.
set U=C:\Bacon8\plugins\rays_space_sim\unreal
"%UE%\Engine\Binaries\Win64\UnrealEditor.exe" "%U%\RaysSpaceSim.uproject" "/Engine/Maps/Entry?game=/Script/Engine.GameModeBase" -game -RenderOffscreen -ResX=900 -ResY=1200 -nosound -unattended -nosplash -log=B8Preview.log "-B8Preview=%~1;%~2;%~3;%~4;%~5" %6 %7 %8
