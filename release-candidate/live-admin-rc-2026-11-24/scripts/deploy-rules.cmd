@echo off
setlocal
set /p CONFIRM=Type DEPLOY_RULES_dormease-1e968_REVIEWED to continue: 
if /I not "%CONFIRM%"=="DEPLOY_RULES_dormease-1e968_REVIEWED" exit /b 2
cd /d "%~dp0.."
firebase deploy --only firestore:rules --config firebase.json --project dormease-1e968
exit /b %ERRORLEVEL%
