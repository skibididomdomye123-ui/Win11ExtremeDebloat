@echo off
chcp 65001 >nul
title Win11 Extreme Debloat
cd /d "%~dp0"
rem Thong so co khoang trang (vd duong dan backup) hay dat trong ngoac kep, vd: Run-Win11Debloat.bat -Restore -BackupPath "C:\Back ups\my-backup"

echo ============================================
echo   Win11 Extreme Debloat - dang mo GUI...
echo   (Neu Windows hoi quyen Admin, hay chon Yes)
echo ============================================
echo.

rem Go dau "blocked" cua file tai tu mang (best-effort, khong loi neu khong co)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "try { Unblock-File -Path '%~dp0Win11Debloat.ps1' -ErrorAction SilentlyContinue } catch {}"

rem Chay script chinh. Script se tu xin quyen Admin neu chua co.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Win11Debloat.ps1" %*

if errorlevel 1 (
    echo.
    echo Co loi xay ra. Doc log o file Win11Debloat-Log*.txt tren Desktop.
    pause
)
