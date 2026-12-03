: << 'CMDBLOCK'
@echo off
REM Cross-platform polyglot wrapper for t-stack lifecycle hook scripts.
REM Polyglot wrapper pattern and Git Bash discovery adapted from obra/superpowers
REM (https://github.com/obra/superpowers, MIT License, Copyright (c) 2025 Jesse Vincent).
REM See THIRD_PARTY_NOTICES.md for the full third-party license text.
REM Windows: cmd.exe runs this batch block, locates Git Bash / bash.exe, and runs the script.
REM Unix: sh/bash ignores the CMDBLOCK heredoc and executes the POSIX half below.
REM Usage: run-hook.cmd <script-name> [args...]

if "%~1"=="" (
    exit /b 0
)

setlocal
set "HOOK_DIR=%~dp0"

if /i "%~1"=="agy-usage-summary" goto :fast_agy_usage
goto :run_via_bash

:fast_agy_usage
if /i "%TSTACK_USAGE_HOOK%"=="off" ( echo {} & exit /b 0 )
if /i "%TSTACK_USAGE_HOOK%"=="0" ( echo {} & exit /b 0 )
if /i "%TSTACK_USAGE_HOOK%"=="false" ( echo {} & exit /b 0 )
set "CORE_PY="
if defined PLUGIN_ROOT if exist "%PLUGIN_ROOT%\skills\tstack\scripts\t-usage-core.py" set "CORE_PY=%PLUGIN_ROOT%\skills\tstack\scripts\t-usage-core.py"
if not defined CORE_PY if exist "%HOOK_DIR%..\skills\tstack\scripts\t-usage-core.py" set "CORE_PY=%HOOK_DIR%..\skills\tstack\scripts\t-usage-core.py"
if not defined CORE_PY goto :run_via_bash
set "PY_EXE="
if defined SystemRoot for /f "delims=" %%P in ('"%SystemRoot%\System32\where.exe" $PATH:python 2^>nul') do if not defined PY_EXE if /i not "%%~dpP"=="%LOCALAPPDATA%\Microsoft\WindowsApps\" set "PY_EXE=%%P"
if not defined PY_EXE if defined SystemRoot for /f "delims=" %%P in ('"%SystemRoot%\System32\where.exe" $PATH:python3 2^>nul') do if not defined PY_EXE if /i not "%%~dpP"=="%LOCALAPPDATA%\Microsoft\WindowsApps\" set "PY_EXE=%%P"
if not defined PY_EXE goto :run_via_bash
"%PY_EXE%" "%CORE_PY%" --hook-mode 2>nul
if %errorlevel% neq 0 echo {}
exit /b 0

:run_via_bash
set "BASH_EXE="

if exist "C:\Program Files\Git\bin\bash.exe" set "BASH_EXE=C:\Program Files\Git\bin\bash.exe"
if not defined BASH_EXE if exist "C:\Program Files (x86)\Git\bin\bash.exe" set "BASH_EXE=C:\Program Files (x86)\Git\bin\bash.exe"
if not defined BASH_EXE if defined LOCALAPPDATA if exist "%LOCALAPPDATA%\Programs\Git\bin\bash.exe" set "BASH_EXE=%LOCALAPPDATA%\Programs\Git\bin\bash.exe"
if not defined BASH_EXE if defined SystemRoot for /f "delims=" %%B in ('"%SystemRoot%\System32\where.exe" $PATH:bash 2^>nul') do if not defined BASH_EXE if not "%%~xB"=="" if /i not "%%~dpB"=="%SystemRoot%\System32\" if /i not "%%~dpB"=="%SystemRoot%\Sysnative\" if /i not "%%~dpB"=="%LOCALAPPDATA%\Microsoft\WindowsApps\" set "BASH_EXE=%%B"

if not defined BASH_EXE (
    if /i "%~1"=="agy-session-resume" echo {}
    if /i "%~1"=="agy-usage-summary" echo {}
    exit /b 0
)

"%BASH_EXE%" "%HOOK_DIR%%~1" %2 %3 %4 %5 %6 %7 %8 %9
exit /b %ERRORLEVEL%
CMDBLOCK

case "$0" in
  */*|*\\*) SCRIPT_DIR="${0%[/\\]*}" ;;
  *) SCRIPT_DIR="." ;;
esac
SCRIPT_NAME="$1"
shift

if [ -n "${BASH:-}" ]; then
  shell="$BASH"
elif command -v bash >/dev/null 2>&1; then
  shell="bash"
elif command -v zsh >/dev/null 2>&1; then
  shell="zsh"
else
  if [ "$SCRIPT_NAME" = "agy-session-resume" ] || [ "$SCRIPT_NAME" = "agy-usage-summary" ]; then
    printf '{}\n'
  fi
  exit 0
fi

exec "$shell" "${SCRIPT_DIR}/${SCRIPT_NAME}" "$@"
