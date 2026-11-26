@echo off
rem Luanti 메인 메뉴를 연다. 월드(Castle_VoxeLibre, Castle_MTG)와 모드는 메뉴에서 고른다.
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\start_luanti.ps1"
if errorlevel 1 pause
