@echo off
rem ============================================================
rem  ARKdays! backup.cmd - push current repo to local bare mirror
rem  Usage:  _tools\backup.cmd   (run only after confirming the backup scope)
rem  Restore: git clone D:\git-backups\arkdays-new.git <target-dir>
rem ============================================================
setlocal
for %%I in ("%~dp0..") do set "ROOT=%%~fI"
set "MIRROR=D:\git-backups\arkdays-new.git"

if not exist "%MIRROR%" (
    echo [ERROR] Backup mirror not found: %MIRROR%
    echo Run the initial mirror setup first, or create it with:
    echo   git clone --bare "%ROOT%" "%MIRROR%"
    exit /b 1
)

echo [1/2] Pushing to mirror: %MIRROR%
git -C "%ROOT%" push --mirror "%MIRROR%" || goto :fail

echo [2/2] Verifying mirror HEAD...
for /f "delims=" %%h in ('git -C "%MIRROR%" rev-parse --short HEAD') do set "MIRROR_HEAD=%%h"
for /f "delims=" %%h in ('git -C "%ROOT%" rev-parse --short HEAD') do set "LOCAL_HEAD=%%h"

if "%MIRROR_HEAD%"=="%LOCAL_HEAD%" (
    echo BACKUP OK - mirror at %MIRROR_HEAD%
    exit /b 0
)
echo [WARN] Mirror head (%MIRROR_HEAD%) differs from local (%LOCAL_HEAD%)
exit /b 1

:fail
echo BACKUP FAILED
exit /b 1
