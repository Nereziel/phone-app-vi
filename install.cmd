@echo off
setlocal DisableDelayedExpansion
set "preview="
if /i "%~1"=="--dry-run" (
    set "preview=/L"
    shift
)
set "root=%~1"
if /i "%~2"=="--dry-run" set "preview=/L"
if not defined root set /p "root=VISE runner directory: "
if not defined root exit /b 1
if not exist "%root%\scripts\" (
    echo Runner scripts directory missing: "%root%"
    exit /b 1
)
if not exist "%root%\plugins\" (
    echo Runner plugins directory missing: "%root%"
    exit /b 1
)
if not exist "%~dp0plugins\vice_services.asi" (
    echo Missing compiled ASI. Download the Windows build artifact, not the source archive.
    exit /b 1
)
if not exist "%~dp0scripts\vice_services.luau" exit /b 1
echo Close the runner before installing. This copies only Vice Services files.
robocopy "%~dp0scripts" "%root%\scripts" vice_services.luau /R:2 /W:1 /NP %preview%
if errorlevel 8 exit /b 1
robocopy "%~dp0scripts\lib" "%root%\scripts\lib" vcser_*.luau /R:2 /W:1 /NP %preview%
if errorlevel 8 exit /b 1
robocopy "%~dp0scripts\icons" "%root%\scripts\icons" vice_services.png /R:2 /W:1 /NP %preview%
if errorlevel 8 exit /b 1
robocopy "%~dp0plugins" "%root%\plugins" vice_services.asi /R:2 /W:1 /NP %preview%
if errorlevel 8 exit /b 1
if defined preview (
    echo Dry run complete. No files copied.
) else (
    echo Vice Services installed. Start the runner normally.
)
exit /b 0
