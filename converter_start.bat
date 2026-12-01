@echo off
rem 마인크래프트(Java) 세이브 -> Luanti 월드 변환기 창을 연다. (처음이면 의존성 설치: python -m pip install -r converter\requirements.txt)
chcp 65001 >nul
cd /d "%~dp0"
python -m converter
if errorlevel 1 (
  echo.
  echo 변환기를 실행하지 못했습니다. 파이썬 3.11 이상과 의존성 설치를 확인하세요:
  echo   python -m pip install -r converter\requirements.txt
  pause
)
