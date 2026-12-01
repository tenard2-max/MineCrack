"""시작 위치를 Luanti 월드의 DB 두 개에 기록한다. (ORD-030)

변환한 월드는 원래 마인크래프트 스폰 근처에만 블록이 있고, Luanti 는 새 플레이어를 원점 부근에 놓는다.
그곳은 빈 허공이라 첫 접속 때 바로 추락해 죽었다. 그래서 변환기가 시작 위치를 직접 기록한다.

  * players.sqlite    : 플레이어 `singleplayer` 행을 미리 만들어, 첫 접속 때 그 위치에서 시작하게 한다.
  * mod_storage.sqlite: VoxeLibre(mcl_spawn)의 월드 스폰. 사망 후 리스폰도 이 위치로 간다.

스키마는 손으로 만든 것이 아니라 Luanti 5.18 이 직접 만든 DB 의 sqlite_master 를 그대로 옮긴 것이다.
(엔진은 `CREATE TABLE IF NOT EXISTS` 로 열기 때문에 4개 테이블을 모두 같은 모양으로 둔다.
 테스트는 같은 스키마인지를 비교하고, 가능하면 실제 엔진이 만든 DB 와도 비교한다.)

위치 저장 단위: 플레이어 위치는 "노드 좌표 x BS(10)" 로 저장된다.
  이 변환기가 만든 월드의 엔진 기록 행 예) posX=-10, posY=-5125, posZ=-10  ->  실제 (-1, -512.5, -1)
VoxeLibre 월드 스폰은 core.pos_to_string 형식 문자열 "(x,y,z)" 이다. (mcl_spawn/init.lua 의
get_world_spawn_pos 가 mod_storage 의 'mcl_spawn_world_spawn_point' 를 string_to_pos 로 읽음)
"""

from __future__ import annotations

import shutil
import sqlite3
from dataclasses import dataclass, field
from pathlib import Path

from .startpoint import StartPosition

PLAYERS_DB_NAME = "players.sqlite"
MOD_STORAGE_DB_NAME = "mod_storage.sqlite"

PLAYER_NAME = "singleplayer"          # Luanti 싱글플레이(메뉴에서 월드 시작)의 플레이어 이름
POSITION_SCALE = 10                   # 엔진 내부 단위 BS: 저장 위치 = 노드 좌표 x 10
DEFAULT_PITCH = 0.0
DEFAULT_YAW = 0.0
FULL_HEALTH = 20                      # 하트 10칸 (VoxeLibre 의 최대 체력)
FULL_BREATH = 10

WORLD_SPAWN_MOD_NAME = "mcl_spawn"
WORLD_SPAWN_KEY = "mcl_spawn_world_spawn_point"

# Luanti 5.18 이 만든 sqlite_master 의 CREATE 문 (공백/탭까지 그대로)
PLAYERS_SCHEMA: tuple[tuple[str, str], ...] = (
    ("player",
     "CREATE TABLE `player` (`name` TEXT NOT NULL,`pitch` NUMERIC NOT NULL,`yaw` NUMERIC NOT NULL,"
     "`posX` NUMERIC NOT NULL,`posY` NUMERIC NOT NULL,`posZ` NUMERIC NOT NULL,`hp` INT NOT NULL,"
     "`breath` INT NOT NULL,`creation_date` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,"
     "`modification_date` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,PRIMARY KEY (`name`))"),
    ("player_metadata",
     "CREATE TABLE `player_metadata` (    `player` TEXT NOT NULL,    `metadata` TEXT NOT NULL,    "
     "`value` TEXT NOT NULL,    PRIMARY KEY(`player`, `metadata`),    "
     "FOREIGN KEY (`player`) REFERENCES player (`name`) ON DELETE CASCADE )"),
    ("player_inventories",
     "CREATE TABLE `player_inventories` (   `player` TEXT NOT NULL,\t`inv_id` INT NOT NULL,\t"
     "`inv_width` INT NOT NULL,\t`inv_name` TEXT NOT NULL DEFAULT '',\t`inv_size` INT NOT NULL,\t"
     "PRIMARY KEY(player, inv_id),   FOREIGN KEY (`player`) REFERENCES player (`name`) ON DELETE CASCADE )"),
    ("player_inventory_items",
     "CREATE TABLE `player_inventory_items` (   `player` TEXT NOT NULL,\t`inv_id` INT NOT NULL,\t"
     "`slot_id` INT NOT NULL,\t`item` TEXT NOT NULL DEFAULT '',\tPRIMARY KEY(player, inv_id, slot_id),   "
     "FOREIGN KEY (`player`) REFERENCES player (`name`) ON DELETE CASCADE )"),
)

MOD_STORAGE_SCHEMA: tuple[tuple[str, str], ...] = (
    ("entries",
     "CREATE TABLE `entries` (\n\t`modname` TEXT NOT NULL,\n\t`key` BLOB NOT NULL,\n\t`value` BLOB NOT NULL,\n"
     "\tPRIMARY KEY (`modname`, `key`)\n)"),
)


@dataclass
class StartFilesResult:
    """기록 결과. 보고서와 화면 문구에 쓴다."""

    written: list[str] = field(default_factory=list)       # 기록한 파일 이름
    skipped: list[str] = field(default_factory=list)       # 이미 있어서 건드리지 않은 파일 이름
    backups: list[Path] = field(default_factory=list)      # replace_existing 으로 만든 백업 파일


def format_world_spawn(start: StartPosition) -> str:
    """core.pos_to_string 과 같은 형식: 정수는 소수점 없이 '(x,y,z)'."""
    return f"({start.x},{start.y},{start.z})"


def stored_player_position(start: StartPosition) -> tuple[int, int, int]:
    """players.sqlite 의 posX/posY/posZ 값 (노드 좌표 x BS)."""
    return start.x * POSITION_SCALE, start.y * POSITION_SCALE, start.z * POSITION_SCALE


def _create_tables(connection: sqlite3.Connection, schema: tuple[tuple[str, str], ...]) -> None:
    for _table, create_sql in schema:
        # sqlite_master 에 저장되는 문장에는 IF NOT EXISTS 가 남지 않는다. 같은 문장을 되살려 이미 있는 테이블은 그대로 둔다.
        connection.execute(create_sql.replace("CREATE TABLE", "CREATE TABLE IF NOT EXISTS", 1))


def _write_player_row(connection: sqlite3.Connection, start: StartPosition) -> None:
    """singleplayer 행을 만들거나, 있으면 위치/체력/호흡만 고친다. (자세, 생성일, 메타데이터, 인벤토리는 보존)"""
    pos_x, pos_y, pos_z = stored_player_position(start)
    connection.execute(
        "INSERT INTO player (name, pitch, yaw, posX, posY, posZ, hp, breath) VALUES (?, ?, ?, ?, ?, ?, ?, ?) "
        "ON CONFLICT(name) DO UPDATE SET posX=excluded.posX, posY=excluded.posY, posZ=excluded.posZ, "
        "hp=excluded.hp, breath=excluded.breath, modification_date=CURRENT_TIMESTAMP",
        (PLAYER_NAME, DEFAULT_PITCH, DEFAULT_YAW, pos_x, pos_y, pos_z, FULL_HEALTH, FULL_BREATH),
    )


def _write_world_spawn(connection: sqlite3.Connection, start: StartPosition) -> None:
    connection.execute(
        "INSERT OR REPLACE INTO entries (modname, key, value) VALUES (?, ?, ?)",
        (WORLD_SPAWN_MOD_NAME, WORLD_SPAWN_KEY.encode("ascii"), format_world_spawn(start).encode("ascii")),
    )


def _backup_path(path: Path) -> Path:
    """이미 있는 백업을 덮어쓰지 않도록 .bak, .bak2, .bak3 ... 중 비어 있는 이름을 고른다."""
    candidate = path.with_name(path.name + ".bak")
    number = 2
    while candidate.exists():
        candidate = path.with_name(f"{path.name}.bak{number}")
        number += 1
    return candidate


def _write_database(
    database_path: Path,
    schema: tuple[tuple[str, str], ...],
    write_rows,
    start: StartPosition,
    result: StartFilesResult,
    replace_existing: bool,
) -> None:
    if database_path.exists():
        if not replace_existing:
            result.skipped.append(database_path.name)
            return
        backup = _backup_path(database_path)
        shutil.copy2(database_path, backup)
        result.backups.append(backup)
    connection = sqlite3.connect(database_path)
    try:
        _create_tables(connection, schema)
        write_rows(connection, start)
        connection.commit()
    finally:
        connection.close()
    result.written.append(database_path.name)


def write_start_databases(world_dir: Path, start: StartPosition, replace_existing: bool = False) -> StartFilesResult:
    """world_dir 에 players.sqlite 와 mod_storage.sqlite 를 만들어 시작 위치를 기록한다.

    replace_existing=False(변환기 기본): 이미 있는 파일은 건드리지 않고 skipped 에 기록한다.
    replace_existing=True(이미 변환한 월드 보정용): 파일을 .bak 으로 백업한 뒤 행만 고친다.
      Luanti 가 그 월드를 열고 있지 않을 때만 호출해야 한다. (호출자 책임)
    """
    world_dir = Path(world_dir)
    result = StartFilesResult()
    _write_database(world_dir / PLAYERS_DB_NAME, PLAYERS_SCHEMA, _write_player_row, start, result, replace_existing)
    _write_database(world_dir / MOD_STORAGE_DB_NAME, MOD_STORAGE_SCHEMA, _write_world_spawn, start, result,
                    replace_existing)
    return result
