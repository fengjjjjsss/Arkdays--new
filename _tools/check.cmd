@echo off
rem ============================================================
rem  ARKdays! check.cmd - one-click project health check
rem   1. Godot headless import (parses scripts + resources)
rem   2. All-script compile check (verify_scripts.gd; the smoke test only
rem      loads the main scene, so it misses parse errors elsewhere)
rem   3. Smoke test: run 180 frames headless, ensure no crash
rem   5. Pre-commit hook self-test (python; the hook gates every commit, and
rem      its comment-prose heuristic has a regression table)
rem      Doc links: every ](relative path) in *.md must resolve
rem   6. Development-guide structure block vs reality (docs drift;
rem      also checks the local, untracked AGENTS.md entry when present)
rem   7. Retired-path guard (nothing removed by the cleanup may return)
rem   8. Git working tree status
rem Usage: _tools\check.cmd
rem
rem  NOTE: the Steam Godot exe is a GUI-subsystem program, so cmd
rem  would NOT wait for it. Use `start /wait` + the FULL exe path
rem  (going through the godot.cmd shim breaks start /wait waiting).
rem ============================================================
setlocal
for %%I in ("%~dp0..") do set "ROOT=%%~fI"
set "GODOT=D:\steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"

if not exist "%GODOT%" (
    echo [ERROR] Godot exe not found: %GODOT%
    exit /b 1
)

rem 解析可用的 Python：本机的 `python` 可能只是 Microsoft Store 存根（运行返回 9009，
rem 会把第 4~7 步误判为失败），所以先探测真正的解释器，再退回 py 启动器。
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
echo [0/8] Python: %PYTHON%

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

echo [5/8] Doc link check (markdown links must resolve)...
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
