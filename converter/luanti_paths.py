"""설치된 Luanti 의 위치를 찾는 도우미 (winget 포터블 설치 기준).

기존 tools/start_luanti.ps1 과 같은 규칙을 파이썬으로 옮긴 것이다.
  * luanti.exe 위치:  %LOCALAPPDATA%\\Microsoft\\WinGet\\Packages\\LuantiTeam.Luanti*\\**\\luanti.exe
  * 포터블 루트:      luanti.exe 가 있는 bin 폴더의 부모. 월드는 <루트>\\worlds 아래에 둔다.
찾지 못하면 None 을 돌려주며, 호출자(GUI)는 사용자가 직접 폴더를 고르게 한다.
"""

from __future__ import annotations

import os
from pathlib import Path
from typing import Optional


def find_luanti_exe() -> Optional[Path]:
    """환경변수 LUANTI_EXE, 그다음 winget 설치 위치 순으로 luanti.exe 를 찾는다."""
    from_env = os.environ.get("LUANTI_EXE")
    if from_env and Path(from_env).is_file():
        return Path(from_env)

    local_app_data = os.environ.get("LOCALAPPDATA")
    if not local_app_data:
        return None
    package_root = Path(local_app_data) / "Microsoft" / "WinGet" / "Packages"
    if not package_root.is_dir():
        return None
    for package_dir in sorted(package_root.glob("LuantiTeam.Luanti*")):
        for candidate in package_dir.rglob("luanti.exe"):
            return candidate
    return None


def default_worlds_dir() -> Optional[Path]:
    """Luanti 포터블 설치의 worlds 폴더. 설치를 못 찾으면 None."""
    exe = find_luanti_exe()
    if exe is None:
        return None
    return exe.parent.parent / "worlds"
