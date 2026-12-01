@echo off
rem Luanti 메인 메뉴에 "불러오기" 버튼을 추가한다. (Luanti 업데이트 후에는 다시 실행. 되돌리기: patch_menu.bat revert)
chcp 65001 >nul
if /i "%1"=="revert" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\luanti_menu\patch_menu.ps1" -Revert
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\luanti_menu\patch_menu.ps1"
)
pause
