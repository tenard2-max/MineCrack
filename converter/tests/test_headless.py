"""헤드리스 Luanti 서버로 변환 결과 월드를 실제로 열어 보는 통합 테스트.

Luanti 와 third_party/VoxeLibre 가 없으면 건너뛴다. 실행에 수십 초가 걸린다.
(사용자 월드가 아니라 합성 세이브로 만든 임시 월드를 임시 폴더 복사본으로 연다.)
"""

import tempfile
import unittest
from pathlib import Path

from converter.mapblock import best_serialization_version
from converter.pipeline import ConversionOptions, convert_world, to_luanti_position
from converter.playerdb import PLAYERS_SCHEMA
from converter.tests.synthetic import make_numeric_save, make_save
from converter.verify.headless_verify import (
    LuantiNotFoundError, find_game_root, find_luanti_exe, read_databases_via_engine, run_headless,
)

# (MC 좌표, (블록 이름, 상태), 기대 Luanti 노드, 기대 param2)
SAMPLE_BLOCKS = [
    ((3, 64, 5), ("minecraft:stone", {}), "mcl_core:stone", 0),
    ((0, -64, 0), ("minecraft:bedrock", {}), "mcl_core:bedrock", 0),
    ((1, 64, 1), ("minecraft:oak_log", {"axis": "x"}), "mcl_core:tree", 12),
    ((2, 64, 1), ("minecraft:oak_stairs", {"facing": "east", "half": "top", "shape": "straight"}),
     "mcl_stairs:stair_wood", 23),
    ((4, 64, 1), ("minecraft:wall_torch", {"facing": "north"}), "mcl_torches:torch_wall", 5),
    ((5, 64, 1), ("minecraft:water", {"level": "0"}), "mcl_core:water_source", 0),
    ((6, 64, 1), ("minecraft:grass_block", {"snowy": "false"}), "mcl_core:dirt_with_grass", 0),
    ((7, 64, 1), ("minecraft:chest", {"facing": "north", "type": "single"}), "mcl_chests:chest_small", 2),
    ((-1, 70, -1), ("minecraft:cobblestone", {}), "mcl_core:cobble", 0),
    ((17, 70, 20), ("minecraft:glass", {}), "mcl_core:glass", 0),
]


def headless_environment_available() -> bool:
    try:
        find_luanti_exe()
        find_game_root()
    except LuantiNotFoundError:
        return False
    return True


@unittest.skipUnless(headless_environment_available(), "Luanti 또는 third_party/VoxeLibre 가 없어 건너뜀")
class HeadlessLoadTest(unittest.TestCase):
    def _convert_and_verify(self, serialization_version: int) -> None:
        options = ConversionOptions(world_name="headless", serialization_version=serialization_version)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            blocks_by_chunk: dict = {}
            for (x, y, z), state, _, _ in SAMPLE_BLOCKS:
                blocks_by_chunk.setdefault((x // 16, z // 16), {})[(x, y, z)] = state
            make_save(root / "save", blocks_by_chunk)
            report = convert_world(root / "save", root / "out", options)

            expected_nodes = []
            for (x, y, z), _, node_name, param2 in SAMPLE_BLOCKS:
                luanti_x, luanti_y, luanti_z = to_luanti_position(x, y, z, report.options)
                expected_nodes.append({"x": luanti_x, "y": luanti_y, "z": luanti_z, "name": node_name, "param2": param2})
            # 변환 영역 안의 공기도 공기로 읽혀야 한다
            expected_nodes.append({"x": 8, "y": 80, "z": -9, "name": "air"})

            result = run_headless(report.output_dir, {"nodes": expected_nodes})
        details = "\n".join(result.verify_lines + result.error_lines[:20])
        self.assertTrue(result.finished, f"검증이 끝까지 실행되지 않았습니다:\n{details}")
        self.assertEqual(result.fail_count, 0, details)
        self.assertEqual(result.ok_count, len(expected_nodes), details)
        self.assertEqual(result.error_lines, [], details)

    def test_converted_world_has_sunlight_and_dark_caves(self) -> None:
        """엔진은 param1 을 다시 계산해 주지 않으므로, 변환기가 쓴 조명이 실제로 읽히는지 확인한다."""
        options = ConversionOptions(world_name="light")
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            stone = ("minecraft:stone", {})
            chunks: dict = {}
            for chunk_x in range(3):
                for chunk_z in range(3):
                    blocks = {}
                    for x in range(16):
                        for z in range(16):
                            for y in range(50, 64):
                                blocks[(chunk_x * 16 + x, y, chunk_z * 16 + z)] = stone
                    chunks[(chunk_x, chunk_z)] = blocks
            # 중앙 청크(1,1) 땅속에 밀폐된 작은 동굴 + 횃불 방
            chunks[(1, 1)].pop((24, 55, 24))
            for x in range(20, 24):
                chunks[(1, 1)].pop((x, 58, 24), None)
            chunks[(1, 1)][(20, 58, 24)] = ("minecraft:torch", {})
            make_save(root / "save", chunks)
            report = convert_world(root / "save", root / "out", options)

            def luanti(x: int, y: int, z: int) -> dict:
                luanti_x, luanti_y, luanti_z = to_luanti_position(x, y, z, report.options)
                return {"x": luanti_x, "y": luanti_y, "z": luanti_z}

            expect = {
                "nodes": [dict(luanti(24, 70, 24), name="air"), dict(luanti(24, 55, 24), name="air")],
                "expect_light": [
                    dict(luanti(24, 70, 24), min=15, max=15),                 # 열린 하늘, 낮
                    dict(luanti(24, 70, 24), min=0, max=3, time=0.0),         # 같은 곳, 한밤중 (엔진의 최소 밤 밝기 ~2, 인공 빛 없음)
                    dict(luanti(24, 55, 24), min=0, max=0),                   # 밀폐 동굴: 완전한 어둠
                    dict(luanti(21, 58, 24), min=12, max=14),                 # 횃불 근처(1칸 거리 = 13)
                    dict(luanti(21, 58, 24), min=12, max=14, time=0.0),       # 횃불 빛은 한밤중에도 있음
                ],
            }
            result = run_headless(report.output_dir, expect)
        details = "\n".join(result.verify_lines + result.error_lines[:20])
        self.assertTrue(result.finished, details)
        self.assertEqual(result.fail_count, 0, details)
        self.assertEqual(result.ok_count, 7, details)

    def test_legacy_numeric_world_loads_in_voxelibre(self) -> None:
        """1.2~1.12 숫자 ID 세이브: 자동 y 오프셋(-62)으로 바닥 베드록이 VoxeLibre 바닥에 오고 문 윗칸 방향이 맞다."""
        legacy_blocks = [
            ((0, 0, 0), (7, 0), "mcl_core:bedrock", 0),
            ((1, 64, 1), (35, 14), "mcl_wool:red", 0),
            ((2, 64, 1), (17, 4), "mcl_core:tree", 12),
            ((3, 64, 1), (64, 3), "mcl_doors:wooden_door_b_1", 2),    # 아랫칸 north
            ((3, 65, 1), (64, 8), "mcl_doors:wooden_door_t_1", 2),    # 윗칸: 방향은 아랫칸에서
            ((4, 255, 1), (1, 0), "mcl_core:stone", 0),
        ]
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            make_numeric_save(root / "save", {(0, 0): {position: block for position, block, _, _ in legacy_blocks}})
            report = convert_world(root / "save", root / "out", ConversionOptions(world_name="legacy"))
            self.assertEqual(report.options.y_offset, -62)
            expected_nodes = []
            for (x, y, z), _, node_name, param2 in legacy_blocks:
                luanti_x, luanti_y, luanti_z = to_luanti_position(x, y, z, report.options)
                expected_nodes.append({"x": luanti_x, "y": luanti_y, "z": luanti_z, "name": node_name, "param2": param2})
            result = run_headless(report.output_dir, {"nodes": expected_nodes})
        details = "\n".join(result.verify_lines + result.error_lines[:20])
        self.assertTrue(result.finished, details)
        self.assertEqual(result.fail_count, 0, details)
        self.assertEqual(result.ok_count, len(expected_nodes), details)
        self.assertEqual(result.error_lines, [], details)

    def test_voxelibre_reads_world_spawn_and_engine_reads_player_database(self) -> None:
        """시작 위치(ORD-030): 게임이 월드 스폰으로 읽고, 엔진이 플레이어 행을 거부 없이 같은 값으로 읽는다."""
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            make_save(root / "save", {(0, 0): {(0, 64, 0): ("minecraft:stone", {})}})
            report = convert_world(root / "save", root / "out", ConversionOptions(world_name="start"))
            start = report.start_position
            self.assertEqual((start.x, start.y, start.z), (0, 67, -1))

            result = run_headless(report.output_dir, {
                "nodes": [{"x": 0, "y": 66, "z": -1, "name": "mcl_core:stone"},
                          {"x": 0, "y": 67, "z": -1, "name": "air"}],
                "world_spawn": {"x": start.x, "y": start.y, "z": start.z},
            })
            details = "\n".join(result.verify_lines + result.error_lines[:20])
            self.assertTrue(result.finished, details)
            self.assertEqual((result.fail_count, result.ok_count), (0, 3), details)
            self.assertEqual(result.error_lines, [], details)

            readback = read_databases_via_engine(report.output_dir)
        self.assertEqual(readback.player_fields["name"], "singleplayer")
        self.assertEqual(readback.player_fields["position"], "(0,670,-10)")     # 노드 좌표 x BS(10)
        self.assertEqual(readback.player_fields["hp"], "20")
        self.assertEqual(readback.player_fields["breath"], "10")
        self.assertEqual(readback.mod_storage["mcl_spawn"], {"mcl_spawn_world_spawn_point": "(0,67,-1)"})
        # 엔진이 처음부터 새로 만든 players.sqlite 의 스키마와 우리가 쓴 스키마가 같다
        self.assertEqual(readback.engine_players_schema, dict(PLAYERS_SCHEMA))

    def test_version_28_world_loads_in_voxelibre(self) -> None:
        self._convert_and_verify(28)

    @unittest.skipIf(best_serialization_version() < 29, "zstd 를 쓸 수 없어 v29 는 건너뜀")
    def test_version_29_world_loads_in_voxelibre(self) -> None:
        self._convert_and_verify(29)


if __name__ == "__main__":
    unittest.main()
