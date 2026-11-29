@echo off
rem The asset pipeline's build (art\pipeline\build.cmd) with a log: art_build.cmd [--check]
call "%~dp0paths.cmd"
cd /d C:\Bacon8\art\pipeline
call build.cmd %* > C:\Bacon8\tmp\art_build.log 2>&1
echo EXIT %errorlevel% >> C:\Bacon8\tmp\art_build.log
