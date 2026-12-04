@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo ============================================================
echo  Day code len GitHub de tu dong build file .ipa (macOS CI)
echo ============================================================
echo 1. Tao 1 repo trong tren https://github.com/new
echo 2. Copy link HTTPS repo (vd: https://github.com/tenban/nsovtidol-ios.git)
echo.
set /p REPO_URL=Dan link repo GitHub cua ban vao day roi bam Enter: 
if "%REPO_URL%"=="" (
  echo Ban chua nhap link repo!
  pause
  exit /b 1
)
git remote remove origin 2>nul
git remote add origin "%REPO_URL%"
git push -u origin main
echo.
echo ============================================================
echo XONG! Mo tab "Actions" tren repo GitHub cua ban, doi ~3 phut
echo roi tai file "NSOVTIDOL-QLTK-unsigned.ipa" o muc Artifacts!
echo ============================================================
pause
