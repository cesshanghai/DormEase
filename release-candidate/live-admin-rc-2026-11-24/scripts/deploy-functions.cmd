@echo off
setlocal
set /p CONFIRM=Type DEPLOY_FUNCTIONS_dormease-1e968_SCHEDULED_BILLING_REVIEWED to continue: 
if /I not "%CONFIRM%"=="DEPLOY_FUNCTIONS_dormease-1e968_SCHEDULED_BILLING_REVIEWED" exit /b 2
cd /d "%~dp0.."
firebase deploy --only functions --config firebase.json --project dormease-1e968
exit /b %ERRORLEVEL%
