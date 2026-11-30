@echo off
setlocal
cd /d "%~dp0.."
if not exist "admin-web\build\admin-live-rc\index.html" (
  echo Live Admin RC artifact is missing. Build it before deploying.
  exit /b 3
)
set /p CONFIRM=Type DEPLOY_HOSTING_dormease-1e968_REVIEWED to continue: 
if /I not "%CONFIRM%"=="DEPLOY_HOSTING_dormease-1e968_REVIEWED" exit /b 2
firebase deploy --only hosting --config firebase.admin-live-rc.json --project dormease-1e968
exit /b %ERRORLEVEL%
