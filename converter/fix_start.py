"""이미 변환한 월드의 시작 위치를 고친다. (ORD-030)

시작 위치 기록이 없던 옛 변환기로 만든 월드는 첫 접속에서 원점 허공에 떨어진다.
월드를 다시 변환하지 않고(수십 초~수 분) players.sqlite / mod_storage.sqlite 만 고친다. 로직은 변환기와 같다.
(변환한 맵블록을 읽어 스폰 기둥의 지면 위를 찾고, 플레이어 행과 VoxeLibre 월드 스폰을 기록)

사용 예:
    python -m converter.fix_start "<Luanti worlds>\\내 월드" --near 2046 2493
      --near X Z : 우선 시도할 Luanti 노드 기둥. 변환 보고서의 '원래 스폰 위치 -> Luanti 좌표 (x, y, z)' 의 x 와 z.
                   생략하면 변환 영역 중심 부근에서 지면을 찾는다.
      --dry-run  : 찾기만 하고 파일은 고치지 않는다.

안전 장치:
  * Luanti 가 실행 중이면 고치지 않는다. (실행 중이면 종료할 때 DB 를 덮어써 버린다)
  * 고치기 전에 두 DB 파일을 같은 폴더에 .bak 으로 백업한다. 맵 데이터(map.sqlite)는 열기만 하고 쓰지 않는다.
  * 플레이어 행은 위치/체력(20)/호흡만 바꾸고 자세, 인벤토리, 메타데이터는 그대로 둔다.
"""

from __future__ import annotations

import argparse
import sqlite3
import subprocess
import sys
from pathlib import Path
from typing import Optional

from .playerdb import PLAYER_NAME, PLAYERS_DB_NAME, POSITION_SCALE, write_start_databases
from .startpoint import find_start_position


def is_luanti_running() -> bool:
    """luanti.exe 프로세스가 있으면 True. Windows 에서만 확인할 수 있다 (다른 OS 는 False)."""
    if sys.platform != "win32":
        return False
    completed = subprocess.run(["tasklist", "/FI", "IMAGENAME eq luanti.exe", "/NH"],
                               capture_output=True, text=True, check=False)
    return "luanti.exe" in completed.stdout.lower()


def read_player_summary(world_dir: Path) -> str:
    """players.sqlite 의 singleplayer 행을 사람이 읽는 한 줄로 (없으면 안내 문구)."""
    database = Path(world_dir) / PLAYERS_DB_NAME
    if not database.exists():
        return f"({PLAYERS_DB_NAME} 없음)"
    connection = sqlite3.connect(database.resolve().as_uri() + "?mode=ro", uri=True)
    try:
        row = connection.execute("SELECT posX, posY, posZ, hp, breath FROM player WHERE name = ?",
                                 (PLAYER_NAME,)).fetchone()
    finally:
        connection.close()
    if row is None:
        return f"({PLAYER_NAME} 행 없음)"
    pos_x, pos_y, pos_z, hp, breath = row
    return (f"저장 위치 ({pos_x:g}, {pos_y:g}, {pos_z:g}) = 실제 ({pos_x / POSITION_SCALE:g}, "
            f"{pos_y / POSITION_SCALE:g}, {pos_z / POSITION_SCALE:g}), hp {hp}, breath {breath}")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="python -m converter.fix_start",
        description="이미 변환한 Luanti 월드의 시작 위치(players.sqlite, mod_storage.sqlite)를 고칩니다. Luanti 를 끈 상태에서 실행하세요.",
    )
    parser.add_argument("world", type=Path, help="변환한 월드 폴더 (map.sqlite 가 있는 곳)")
    parser.add_argument("--near", type=int, nargs=2, metavar=("X", "Z"), help="우선 시도할 Luanti 노드 기둥 x z")
    parser.add_argument("--dry-run", action="store_true", help="위치만 찾아 보여 주고 파일은 고치지 않는다")
    return parser


def run_fix_start(arguments: Optional[list[str]] = None) -> int:
    parsed = build_parser().parse_args(arguments)
    world_dir: Path = parsed.world
    if not (world_dir / "map.sqlite").is_file() or not (world_dir / "world.mt").is_file():
        print(f"월드 폴더가 아닙니다 (map.sqlite, world.mt 가 있어야 함): {world_dir}", file=sys.stderr)
        return 2
    if not parsed.dry_run and is_luanti_running():
        print("Luanti 가 실행 중입니다. 종료한 뒤 다시 실행하세요. (고치지 않았습니다)", file=sys.stderr)
        return 3

    start = find_start_position(world_dir / "map.sqlite", None if parsed.near is None else tuple(parsed.near))
    if start is None:
        print("지면이 있는 맵블록을 찾지 못했습니다. (고치지 않았습니다)", file=sys.stderr)
        return 1
    print(f"시작 위치: ({start.x}, {start.y}, {start.z})  - {start.description}, 발 아래 {start.surface_node}")
    print(f"이전: {read_player_summary(world_dir)}")
    if parsed.dry_run:
        print("--dry-run: 파일을 고치지 않았습니다.")
        return 0
    result = write_start_databases(world_dir, start, replace_existing=True)
    for backup in result.backups:
        print(f"백업: {backup}")
    print(f"고친 파일: {', '.join(result.written)}")
    print(f"이후: {read_player_summary(world_dir)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(run_fix_start())
