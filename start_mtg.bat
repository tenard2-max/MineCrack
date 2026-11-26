@echo off
rem Castle_MTG 월드로 바로 들어간다. (Minetest Game + castle, nativevillages, ruined_structures 등)
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\start_luanti.ps1" -World Castle_MTG -GameId minetest
if errorlevel 1 pause
