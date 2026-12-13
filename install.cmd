@echo off
setlocal
set "dest=D:\gta\vodka\scripts"
set "preview="
if /i "%~1"=="--dry-run" set "preview=/L"
if not exist "%dest%\" (
    echo Chybi slozka hry "%dest%".
    pause
    exit /b 1
)
robocopy "%~dp0scripts" "%dest%" /E /R:2 /W:1 /NP %preview%
if errorlevel 8 (
    echo Kopirovani Vice Services selhalo.
    pause
    exit /b 1
)
if defined preview (
    echo Pouze nahled. Nic se nezmenilo.
) else (
    echo Vice Services zkopirovano do "%dest%".
)
exit /b 0
