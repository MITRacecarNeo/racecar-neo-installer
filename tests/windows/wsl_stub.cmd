@powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0wsl_stub.ps1" %*
@exit /b %ERRORLEVEL%
