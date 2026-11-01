@echo off
rem ============================================================
rem  ARKdays! check.cmd - one-click project health check
rem   1. Godot headless import (parses scripts + resources)
rem   2. All-script compile check (verify_scripts.gd; the smoke test only
rem      loads the main scene, so it misses parse errors elsewhere)
rem   3. Smoke test: run 180 frames headless, ensure no crash
rem   4. Pre-commit hook self-test (its comment-prose heuristic has a
rem      regression table)
rem   5. Doc links (every ](relative path) in *.md must resolve) and doc
rem      consistency
rem   6. Development-guide structure block vs reality (docs drift;
rem      also checks that AGENTS.md links the development guide)
rem   7. Retired-path guard (nothing removed by the cleanup may return)
rem   8. Git working tree status
rem Usage: _tools\check.cmd
rem
rem  Keep this file pure ASCII with CRLF line endings (.gitattributes
rem  forces CRLF for *.cmd): cmd reads batch files in the console code
rem  page and mis-parses LF-only files, which once resolved ROOT to D:\.
rem
rem  The Steam Godot exe is a GUI-subsystem program, so cmd would NOT
rem  wait for it. Use `start /wait` + the FULL exe path (going through
rem  the godot.cmd shim breaks start /wait waiting).
rem ============================================================
setlocal
pushd "%~dp0.." || (echo [ERROR] Cannot enter project root & exit /b 1)
set "ROOT=%CD%"
popd
if not exist "%ROOT%\project.godot" (
    echo [ERROR] project.godot not found under ROOT=%ROOT%
    exit /b 1
)
set "GODOT=D:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"

if not exist "%GODOT%" (
    echo [ERROR] Godot exe not found: %GODOT%
    exit /b 1
)

rem Find a working Python: the local `python` may be only the Microsoft
rem Store stub (exits 9009 and would fail steps 4-7), so probe a real
rem interpreter first, then fall back to the py launcher.
set "PYTHON="
for %%P in (python.exe) do if not defined PYTHON if not "%%~$PATH:P"=="" (
    "%%~$PATH:P" -c "import sys" >nul 2>nul && set "PYTHON=%%~$PATH:P"
)
if not defined PYTHON (
    py -3 -c "import sys" >nul 2>nul && set "PYTHON=py -3"
)
if not defined PYTHON (
    echo [ERROR] No working Python found - tried python.exe and py -3
    exit /b 1
)
echo [0/8] Root: %ROOT%
echo       Python: %PYTHON%

echo [1/8] Godot headless import...
start /wait "" "%GODOT%" --headless --path "%ROOT%" --import
if errorlevel 1 goto :fail

echo [2/8] All-script compile check (catches parse errors the smoke test misses)...
start /wait "" "%GODOT%" --headless --path "%ROOT%" --script "res://_tools/maintenance/verify_scripts.gd"
if errorlevel 1 goto :fail

echo [3/8] Smoke test: 180 frames headless...
start /wait "" "%GODOT%" --headless --path "%ROOT%" --quit-after 180
if errorlevel 1 goto :fail

echo [4/8] Pre-commit hook self-test...
%PYTHON% "%ROOT%\_tools\git-hooks\test_check_gd.py"
if errorlevel 1 goto :fail

echo [5/8] Doc links and doc consistency...
%PYTHON% "%ROOT%\_tools\maintenance\check_doc_links.py"
if errorlevel 1 goto :fail
%PYTHON% "%ROOT%\_tools\maintenance\verify_docs.py"
if errorlevel 1 goto :fail

echo [6/8] Structure check (development guide vs filesystem)...
%PYTHON% "%ROOT%\_tools\maintenance\check_agents_structure.py"
if errorlevel 1 goto :fail

echo [7/8] Retired-path guard (nothing from before the cleanup may return)...
%PYTHON% "%ROOT%\_tools\maintenance\check_retired_paths.py"
if errorlevel 1 goto :fail

echo [8/8] Git working tree:
git -C "%ROOT%" status --short --branch

echo.
echo ALL CHECKS PASSED
exit /b 0

:fail
echo.
echo CHECK FAILED
exit /b 1
