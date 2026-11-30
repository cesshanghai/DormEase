@echo off
setlocal
echo [DormEase Live Admin RC] Preparing isolated output directory...
cd /d "%~dp0..\admin-web"
if errorlevel 1 (
  echo [DormEase Live Admin RC] Failed to enter the Admin Flutter project directory.
  exit /b 1
)
echo [DormEase Live Admin RC] Invoking Flutter Release build.
echo [DormEase Live Admin RC] Target project confirmation: dormease-1e968
echo [DormEase Live Admin RC] Output: build/admin-live-rc
call flutter build web --release -t lib/main_admin.dart --dart-define=CONFIRM_LIVE_FIREBASE_PROJECT_ID=dormease-1e968 --output=build/admin-live-rc
set "BUILD_EXIT_CODE=%ERRORLEVEL%"
echo [DormEase Live Admin RC] Flutter exited with code %BUILD_EXIT_CODE%.
exit /b %BUILD_EXIT_CODE%
