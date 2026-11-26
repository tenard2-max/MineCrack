@echo off
rem 모드, 게임, 텍스처 팩, 셰이더 설정, 월드를 Luanti 에 (다시) 연결한다. Luanti 를 먼저 종료하세요.
rem 이미 있는 월드는 유지한다. 월드를 새로 만들려면: install_mods.bat -Recreate
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\install_open_mods.ps1" %*
pause
