@echo off
rem Castle_VoxeLibre 월드로 바로 들어간다. (VoxeLibre + Polygonia + 셰이더 + towns, mg_villages 등)
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\start_luanti.ps1" -World Castle_VoxeLibre -GameId VoxeLibre
if errorlevel 1 pause
