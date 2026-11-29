@echo off
setlocal
rem Windows PowerShell 5.1 / x64 / STA; do not bypass execution policy.
set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS_EXE%" (
  echo Windows PowerShell 5.1 is missing.
  pause
  exit /b 1
)
"%PS_EXE%" -NoLogo -NoProfile -STA -File "%~dp0Win11-PrivacySetAndAudit.ps1"
if errorlevel 1 (
  echo.
  echo Privacy Set and Audit reported an error. The console output above may help diagnose it.
  echo If scripts are restricted, follow your organization's execution policy.
  pause
)
endlocal
