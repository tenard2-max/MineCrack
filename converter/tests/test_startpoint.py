"""변환 월드의 시작 위치 기록 테스트 (ORD-030).

변환한 월드는 원래 스폰 부근에만 블록이 있는데, Luanti 는 새 플레이어를 원점에 놓아 추락했다.
변환기가 지면 위 시작 위치를 players.sqlite / mod_storage.sqlite 에 기록하는지, 스키마가 엔진이 만든 것과 같은지,
이미 변환한 월드를 고치는 도구가 안전하게 동작하는지 확인한다.
"""

import sqlite3
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

from converter import fix_start
from converter.playerdb import (
    FULL_BREATH, FULL_HEALTH, MOD_STORAGE_DB_NAME, MOD_STORAGE_SCHEMA, PLAYER_NAME, PLAYERS_DB_NAME, PLAYERS_SCHEMA,
    POSITION_SCALE, WORLD_SPAWN_KEY, WORLD_SPAWN_MOD_NAME, write_start_databases,
)
from converter.pipeline import ConversionOptions, convert_world, render_report_text
from converter.startpoint import (
    SOURCE_CENTER, SOURCE_NEARBY, SOURCE_SPAWN, SPAWN_SEARCH_RADIUS, StartPosition, find_start_position,
)
from converter.tests.synthetic import make_save, write_level_dat

STONE = ("minecraft:stone", {})
LAVA = ("minecraft:lava", {"level": "0"})


def read_schema(database: Path) -> dict:
    connection = sqlite3.connect(database)
    try:
        return dict(connection.execute("SELECT name, sql FROM sqlite_master WHERE type = 'table'").fetchall())
    finally:
        connection.close()


def read_player_row(world_dir: Path):
    connection = sqlite3.connect(world_dir / PLAYERS_DB_NAME)
    try:
        return connection.execute(
            "SELECT name, pitch, yaw, posX, posY, posZ, hp, breath FROM player").fetchall()
    finally:
        connection.close()


def read_world_spawn(world_dir: Path):
    connection = sqlite3.connect(world_dir / MOD_STORAGE_DB_NAME)
    try:
        return connection.execute("SELECT modname, key, value FROM entries").fetchall()
    finally:
        connection.close()


class StartPointTestCase(unittest.TestCase):
    def setUp(self) -> None:
        self._temp = tempfile.TemporaryDirectory()
        self.addCleanup(self._temp.cleanup)
        self.root = Path(self._temp.name)
        self.save = self.root / "save"
        self.output = self.root / "out"

    def convert(self, chunk_blocks: dict, spawn: tuple = (0, 70, 0), **option_values):
        make_save(self.save, chunk_blocks)
        write_level_dat(self.save, spawn=spawn)
        return convert_world(self.save, self.output, ConversionOptions(**option_values))


class ConvertedWorldStartTest(StartPointTestCase):
    def test_start_is_just_above_the_highest_node_of_the_spawn_column(self) -> None:
        # MC (0, 64..80, 0) -> Luanti (0, 66..82, -1). 맨 위(82) 바로 위가 시작 y.
        report = self.convert({(0, 0): {(0, 64, 0): STONE, (0, 80, 0): STONE}})
        self.assertEqual(report.luanti_spawn, (0, 72, -1))
        start = report.start_position
        self.assertEqual((start.x, start.y, start.z), (0, 83, -1))
        self.assertEqual(start.source, SOURCE_SPAWN)
        self.assertEqual(start.surface_node, "mcl_core:stone")

    def test_players_sqlite_has_engine_schema_and_scaled_position(self) -> None:
        report = self.convert({(0, 0): {(0, 64, 0): STONE}})
        start = report.start_position
        self.assertEqual((start.x, start.y, start.z), (0, 67, -1))

        schema = read_schema(report.output_dir / PLAYERS_DB_NAME)
        self.assertEqual(schema, dict(PLAYERS_SCHEMA))      # 4개 테이블 전부, 엔진이 만든 CREATE 문 그대로
        rows = read_player_row(report.output_dir)
        self.assertEqual(rows, [(PLAYER_NAME, 0, 0, 0 * POSITION_SCALE, 67 * POSITION_SCALE, -1 * POSITION_SCALE,
                                 FULL_HEALTH, FULL_BREATH)])

    def test_mod_storage_has_world_spawn_in_pos_to_string_format(self) -> None:
        report = self.convert({(0, 0): {(0, 64, 0): STONE}})
        self.assertEqual(read_schema(report.output_dir / MOD_STORAGE_DB_NAME), dict(MOD_STORAGE_SCHEMA))
        self.assertEqual(read_world_spawn(report.output_dir),
                         [(WORLD_SPAWN_MOD_NAME, WORLD_SPAWN_KEY.encode(), b"(0,67,-1)")])

    def test_report_and_files_mention_start_position(self) -> None:
        report = self.convert({(0, 0): {(0, 64, 0): STONE}})
        text = (report.output_dir / "CONVERSION_REPORT.txt").read_text(encoding="utf-8")
        self.assertIn("시작 위치: (0, 67, -1) (첫 접속 시 자동으로 여기서 시작)", text)
        self.assertIn("/teleport 0 73 -1", text)       # 기존 teleport 안내는 유지
        self.assertEqual(render_report_text(report), text)

    def test_empty_spawn_column_uses_nearest_column_with_ground(self) -> None:
        # 스폰 기둥(Luanti x=0, z=-1)은 비어 있고 두 칸 옆(MC x=2)에만 땅이 있다
        report = self.convert({(0, 0): {(2, 64, 0): STONE}})
        start = report.start_position
        self.assertEqual((start.x, start.y, start.z, start.source), (2, 67, -1, SOURCE_NEARBY))

    def test_spawn_outside_converted_area_falls_back_to_area_center(self) -> None:
        far = SPAWN_SEARCH_RADIUS + 100
        # 땅이 맵블록 기둥의 한가운데가 아니라 가장자리에만 있어도 찾는다 (MC z=5 -> Luanti z=-6)
        report = self.convert({(0, 0): {(5, 64, 5): STONE}}, spawn=(far, 70, far))
        start = report.start_position
        self.assertEqual((start.x, start.y, start.z, start.source), (5, 67, -6, SOURCE_CENTER))

    def test_center_fallback_lands_on_ground(self) -> None:
        far = SPAWN_SEARCH_RADIUS + 100
        report = self.convert({(0, 0): {(8, 64, 7): STONE, (9, 64, 7): STONE}}, spawn=(far, 70, far))
        start = report.start_position
        self.assertEqual(start.source, SOURCE_CENTER)
        self.assertEqual((start.x, start.y, start.z), (8, 67, -8))   # MC z=7 -> Luanti z=-8, 블록 기둥 한가운데는 z=-8
        self.assertEqual(start.surface_node, "mcl_core:stone")

    def test_lava_surface_is_skipped(self) -> None:
        report = self.convert({(0, 0): {(0, 64, 0): STONE, (0, 65, 0): LAVA, (1, 64, 0): STONE}})
        start = report.start_position
        self.assertEqual((start.x, start.z), (1, -1))
        self.assertEqual(start.surface_node, "mcl_core:stone")

    def test_existing_player_files_are_left_alone(self) -> None:
        # 변환기는 항상 새 폴더만 만들지만, 파일이 있으면 건드리지 않는 규칙을 함수 수준에서 확인한다
        world = self.root / "world"
        world.mkdir()
        connection = sqlite3.connect(world / PLAYERS_DB_NAME)
        connection.execute("CREATE TABLE marker (id INTEGER)")
        connection.commit()
        connection.close()
        before = (world / PLAYERS_DB_NAME).read_bytes()
        start = StartPosition(1, 2, 3, SOURCE_SPAWN, "mcl_core:stone")

        result = write_start_databases(world, start)

        self.assertEqual(result.skipped, [PLAYERS_DB_NAME])
        self.assertEqual(result.written, [MOD_STORAGE_DB_NAME])
        self.assertEqual((world / PLAYERS_DB_NAME).read_bytes(), before)
        self.assertEqual(result.backups, [])

    def test_no_blocks_means_no_start_position(self) -> None:
        database = self.root / "map.sqlite"
        connection = sqlite3.connect(database)
        connection.execute("CREATE TABLE blocks (x INTEGER, y INTEGER, z INTEGER, data BLOB NOT NULL, "
                           "PRIMARY KEY (x, z, y))")
        connection.commit()
        connection.close()
        self.assertIsNone(find_start_position(database, (0, 0)))


class RepairExistingWorldTest(StartPointTestCase):
    """이미 변환된(시작 위치 기록이 없고 플레이어가 추락해 죽은) 월드를 고치는 경로."""

    def make_dead_player_world(self) -> Path:
        report = self.convert({(0, 0): {(0, 64, 0): STONE}})
        world = report.output_dir
        # 엔진이 남겼을 법한 상태를 만든다: 추락 위치, hp 0, 메타데이터/인벤토리 보존 확인용 행
        (world / PLAYERS_DB_NAME).unlink()
        (world / MOD_STORAGE_DB_NAME).unlink()
        connection = sqlite3.connect(world / PLAYERS_DB_NAME)
        for _table, create_sql in PLAYERS_SCHEMA:
            connection.execute(create_sql)
        connection.execute("INSERT INTO player (name, pitch, yaw, posX, posY, posZ, hp, breath, creation_date) "
                           "VALUES ('singleplayer', 33.5, 309.75, -10, -5125, -10, 0, 10, '2026-12-01 05:14:05')")
        connection.execute("INSERT INTO player_metadata VALUES ('singleplayer', 'xp', '7')")
        connection.commit()
        connection.close()
        connection = sqlite3.connect(world / MOD_STORAGE_DB_NAME)
        for _table, create_sql in MOD_STORAGE_SCHEMA:
            connection.execute(create_sql)
        connection.execute("INSERT INTO entries VALUES ('vl_tuning', CAST('damage_enabled' AS BLOB), CAST('true' AS BLOB))")
        connection.commit()
        connection.close()
        return world

    def test_repair_moves_player_and_keeps_everything_else(self) -> None:
        world = self.make_dead_player_world()
        start = find_start_position(world / "map.sqlite", (0, -1))

        result = write_start_databases(world, start, replace_existing=True)

        self.assertEqual(sorted(result.written), sorted([PLAYERS_DB_NAME, MOD_STORAGE_DB_NAME]))
        self.assertEqual(len(result.backups), 2)
        self.assertEqual(read_player_row(world),
                         [(PLAYER_NAME, 33.5, 309.75, 0, 67 * POSITION_SCALE, -1 * POSITION_SCALE,
                           FULL_HEALTH, FULL_BREATH)])
        connection = sqlite3.connect(world / PLAYERS_DB_NAME)
        try:
            self.assertEqual(connection.execute("SELECT * FROM player_metadata").fetchall(),
                             [("singleplayer", "xp", "7")])
            self.assertEqual(connection.execute("SELECT creation_date FROM player").fetchone()[0], "2026-12-01 05:14:05")
            self.assertNotEqual(connection.execute("SELECT modification_date FROM player").fetchone()[0],
                                "2026-12-01 05:14:05")
        finally:
            connection.close()
        entries = {(modname, key): value for modname, key, value in read_world_spawn(world)}
        self.assertEqual(entries[(WORLD_SPAWN_MOD_NAME, WORLD_SPAWN_KEY.encode())], b"(0,67,-1)")
        self.assertEqual(entries[("vl_tuning", b"damage_enabled")], b"true")     # 다른 모드 값 보존

    def test_backup_keeps_old_values_and_is_never_overwritten(self) -> None:
        world = self.make_dead_player_world()
        start = StartPosition(0, 67, -1, SOURCE_SPAWN, "mcl_core:stone")
        write_start_databases(world, start, replace_existing=True)
        write_start_databases(world, StartPosition(5, 9, 5, SOURCE_SPAWN, "mcl_core:stone"), replace_existing=True)

        first_backup = sqlite3.connect(world / f"{PLAYERS_DB_NAME}.bak")
        second_backup = sqlite3.connect(world / f"{PLAYERS_DB_NAME}.bak2")
        try:
            self.assertEqual(first_backup.execute("SELECT posY, hp FROM player").fetchone(), (-5125, 0))
            self.assertEqual(second_backup.execute("SELECT posY, hp FROM player").fetchone(), (670, FULL_HEALTH))
        finally:
            first_backup.close()
            second_backup.close()

    def test_repair_creates_files_when_missing(self) -> None:
        report = self.convert({(0, 0): {(0, 64, 0): STONE}})
        world = report.output_dir
        (world / PLAYERS_DB_NAME).unlink()
        (world / MOD_STORAGE_DB_NAME).unlink()
        result = write_start_databases(world, report.start_position, replace_existing=True)
        self.assertEqual(result.backups, [])
        self.assertEqual(len(read_player_row(world)), 1)
        self.assertEqual(len(read_world_spawn(world)), 1)


class FixStartCommandTest(StartPointTestCase):
    def setUp(self) -> None:
        super().setUp()
        report = self.convert({(0, 0): {(0, 64, 0): STONE}})
        self.world = report.output_dir
        (self.world / PLAYERS_DB_NAME).unlink()
        (self.world / MOD_STORAGE_DB_NAME).unlink()

    def run_command(self, *arguments: str, luanti_running: bool = False) -> int:
        with mock.patch.object(fix_start, "is_luanti_running", return_value=luanti_running):
            with mock.patch("builtins.print"):
                return fix_start.run_fix_start([str(self.world), *arguments])

    def test_dry_run_changes_nothing(self) -> None:
        self.assertEqual(self.run_command("--near", "0", "-1", "--dry-run"), 0)
        self.assertFalse((self.world / PLAYERS_DB_NAME).exists())

    def test_fix_writes_files(self) -> None:
        self.assertEqual(self.run_command("--near", "0", "-1"), 0)
        self.assertEqual(read_player_row(self.world)[0][3:6], (0, 670, -10))

    def test_refuses_while_luanti_is_running(self) -> None:
        self.assertEqual(self.run_command(luanti_running=True), 3)
        self.assertFalse((self.world / PLAYERS_DB_NAME).exists())

    def test_rejects_folder_that_is_not_a_world(self) -> None:
        with mock.patch("builtins.print"):
            self.assertEqual(fix_start.run_fix_start([str(self.root)]), 2)

    def test_without_near_uses_area_center(self) -> None:
        self.assertEqual(self.run_command(), 0)
        self.assertEqual(len(read_player_row(self.world)), 1)


if __name__ == "__main__":
    unittest.main()
