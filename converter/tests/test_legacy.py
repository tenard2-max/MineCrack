"""1.18 미만 세이브 지원 테스트 (ORD-029).

합성 청크로 세 가지 옛 형식을 검증한다.
    * 1.2~1.12: 숫자 ID(Blocks/Add) + 메타(Data) -> legacy_blocks.json -> 1.13 이름
    * 1.13~1.15: Palette + BlockStates (항목이 long 경계를 넘나드는 패킹)
    * 1.16~1.17: Palette + BlockStates (경계를 넘지 않는 패킹)
그리고 파이프라인에서의 Y 오프셋 자동 선택(-62), 스폰 teleport 좌표, 표에 없는 ID 집계를 확인한다.
"""

import json
import unittest
from collections import Counter

import numpy as np

from converter.anvil import (
    FORMAT_MODERN, FORMAT_NUMERIC_LEGACY, FORMAT_PALETTE_LEGACY, ChunkFormatError,
    detect_chunk_format, pack_spanning_palette_indices, unpack_spanning_palette_indices,
)
from converter.build_legacy_blocks import build_table
from converter.legacy_blocks import (
    LEGACY_BLOCKS_PATH, UNKNOWN_BLOCK_PREFIX, LegacyBlockTable, default_table, parse_block_state,
)
from converter.level import LevelInfo
from converter.pipeline import (
    LEGACY_Y_OFFSET, MODERN_Y_OFFSET, ConversionOptions, choose_y_offset, convert_world, scan_world,
    to_luanti_position,
)
from converter.tests.synthetic import (
    build_chunk, build_numeric_chunk, build_numeric_section, build_palette_legacy_chunk,
    build_palette_legacy_section, build_section, make_numeric_save, write_region_file,
)
from converter.tests.test_anvil import parse_via_nbt
from converter.tests.test_pipeline import PipelineTestCase, read_world_nodes

BEDROCK_ID, STONE_ID, WOOL_ID, OAK_DOOR_ID, DOUBLE_PLANT_ID, CHEST_ID = 7, 1, 35, 64, 175, 54


def palette_name_at(section, x: int, y: int, z: int) -> str:
    return section.palette[int(section.indices[y, z, x])].name


def palette_entry_at(section, x: int, y: int, z: int):
    return section.palette[int(section.indices[y, z, x])]


class SpanningBitPackingTest(unittest.TestCase):
    def test_known_vector_entry_crosses_long_boundary(self) -> None:
        # 5비트: 항목 12 는 비트 60..64 에 걸친다. 낮은 4비트는 long0 의 60..63, 최상위 1비트는 long1 의 0번 비트.
        word0 = 0
        for slot in range(12):
            word0 |= (slot + 1) << (5 * slot)
        word0 |= 0xF << 60          # 항목 12 의 낮은 4비트 = 1111
        word1 = 0x1                 # 항목 12 의 최상위 비트 = 1  -> 항목 12 = 0b11111 = 31
        word1 |= 0b00110 << 1       # 항목 13 = 6
        packed = np.array([word0, word1] + [0] * 318, dtype=np.uint64)
        indices = unpack_spanning_palette_indices(packed, 5)
        self.assertEqual(indices[:12].tolist(), list(range(1, 13)))
        self.assertEqual(int(indices[12]), 31)
        self.assertEqual(int(indices[13]), 6)

    def test_round_trip_for_every_bit_width(self) -> None:
        rng = np.random.default_rng(99)
        for bits in range(4, 14):
            values = rng.integers(0, 1 << bits, size=4096, dtype=np.uint16)
            packed = np.array(pack_spanning_palette_indices(values, bits), dtype=np.uint64)
            self.assertEqual(packed.shape[0], 4096 * bits // 64)   # 빈틈없이 이어 붙임: 남는 비트가 없다
            self.assertTrue(np.array_equal(unpack_spanning_palette_indices(packed, bits), values), f"bits={bits}")


class LegacyBlockTableTest(unittest.TestCase):
    def test_parse_block_state(self) -> None:
        self.assertEqual(parse_block_state("minecraft:stone"), ("minecraft:stone", {}))
        self.assertEqual(parse_block_state("minecraft:oak_log[axis=x]"), ("minecraft:oak_log", {"axis": "x"}))
        self.assertEqual(parse_block_state("minecraft:oak_stairs[half=top,facing=east]"),
                         ("minecraft:oak_stairs", {"half": "top", "facing": "east"}))

    def test_table_file_has_source_and_license(self) -> None:
        data = json.loads(LEGACY_BLOCKS_PATH.read_text(encoding="utf-8"))
        self.assertIn("minecraft-data", data["source"]["repository"])
        self.assertIn("MIT", data["source"]["license"])
        self.assertEqual(len(data["source"]["commit"]), 40)
        self.assertEqual(data["entry_count"], sum(len(metas) for metas in data["blocks"].values()))

    def test_flattening_examples(self) -> None:
        table = default_table()
        self.assertEqual(table.state_for_key((WOOL_ID << 4) | 0), ("minecraft:white_wool", {}))
        self.assertEqual(table.state_for_key((WOOL_ID << 4) | 14), ("minecraft:red_wool", {}))
        self.assertEqual(table.state_for_key((17 << 4) | 4), ("minecraft:oak_log", {"axis": "x"}))
        self.assertEqual(table.state_for_key(0), ("minecraft:air", {}))

    def test_unknown_meta_falls_back_and_unknown_id_is_named(self) -> None:
        table = default_table()
        self.assertEqual(table.state_for_key((STONE_ID << 4) | 7)[0], "minecraft:stone")      # 없는 메타 -> 메타 0
        self.assertEqual(table.state_for_key((CHEST_ID << 4) | 0)[0], "minecraft:chest")      # 메타 0 도 없으면 가장 작은 메타
        self.assertEqual(table.state_for_key(300 << 4), (f"{UNKNOWN_BLOCK_PREFIX}300", {}))
        self.assertFalse(table.knows_id(300))

    def test_build_script_rejects_unexpected_source(self) -> None:
        with self.assertRaises(ValueError):
            build_table(b'{"blocks": {"1:0": "minecraft:stone"}}')

    def test_every_flattened_name_is_mapped_or_reported(self) -> None:
        """표의 모든 1.13 이름이 대응표에서 해석된다. 기본값(돌)으로 떨어지는 이름은 의도한 몇 개뿐이어야 한다."""
        from converter.blockmap import BlockMap, MatchKind
        block_map = BlockMap.load()
        data = json.loads(LEGACY_BLOCKS_PATH.read_text(encoding="utf-8"))
        names = {parse_block_state(state)[0] for metas in data["blocks"].values() for state in metas.values()}
        defaults = sorted(name for name in names if block_map.resolve(name, {})[1] == MatchKind.DEFAULT)
        self.assertLessEqual(len(defaults), 4, defaults)   # 명령 블록 3종, 구조 블록


class NumericChunkTest(unittest.TestCase):
    def test_ids_metas_and_index_order(self) -> None:
        section = build_numeric_section(0, {(1, 2, 3): (WOOL_ID, 14), (0, 0, 0): (BEDROCK_ID, 0)})
        parsed = parse_via_nbt(build_numeric_chunk(5, -7, [section]))
        self.assertEqual((parsed.chunk_x, parsed.chunk_z, parsed.source_format), (5, -7, FORMAT_NUMERIC_LEGACY))
        only = parsed.sections[0]
        self.assertEqual(palette_name_at(only, 1, 2, 3), "minecraft:red_wool")   # [y=2][z=3][x=1]
        self.assertEqual(palette_name_at(only, 0, 0, 0), "minecraft:bedrock")
        self.assertEqual(palette_name_at(only, 2, 1, 3), "minecraft:air")

    def test_add_nibble_extends_ids_beyond_255(self) -> None:
        section = build_numeric_section(2, {(4, 5, 6): (300, 3), (7, 5, 6): (STONE_ID, 0)})
        self.assertIn("Add", section)
        parsed = parse_via_nbt(build_numeric_chunk(0, 0, [section]))
        self.assertEqual(parsed.sections[0].section_y, 2)
        self.assertEqual(palette_name_at(parsed.sections[0], 4, 5, 6), f"{UNKNOWN_BLOCK_PREFIX}300")
        self.assertEqual(palette_name_at(parsed.sections[0], 7, 5, 6), "minecraft:stone")

    def test_properties_from_meta(self) -> None:
        section = build_numeric_section(0, {(0, 0, 0): (17, 8), (1, 0, 0): (53, 6)})   # 원목 z축, 참나무 계단(위, south)
        parsed = parse_via_nbt(build_numeric_chunk(0, 0, [section]))
        log = palette_entry_at(parsed.sections[0], 0, 0, 0)
        stairs = palette_entry_at(parsed.sections[0], 1, 0, 0)
        self.assertEqual((log.name, log.properties), ("minecraft:oak_log", {"axis": "z"}))
        self.assertEqual(stairs.name, "minecraft:oak_stairs")
        self.assertEqual((stairs.properties["half"], stairs.properties["facing"]), ("top", "south"))

    def test_chunk_without_data_version_and_unpopulated_chunk(self) -> None:
        root = build_numeric_chunk(0, 0, [build_numeric_section(0, {(0, 0, 0): (STONE_ID, 0)})], terrain_populated=0)
        self.assertNotIn("DataVersion", root)
        parsed = parse_via_nbt(root)
        self.assertIsNotNone(parsed)          # 장식 전 청크도 변환한다 (DEC-053)
        self.assertTrue(parsed.unpopulated)
        self.assertEqual(parsed.data_version, 0)

    def test_1_12_chunk_with_data_version(self) -> None:
        root = build_numeric_chunk(0, 0, [build_numeric_section(0, {(0, 0, 0): (WOOL_ID, 5)})], data_version=1343)
        parsed = parse_via_nbt(root)
        self.assertEqual(palette_name_at(parsed.sections[0], 0, 0, 0), "minecraft:lime_wool")

    def test_door_upper_half_takes_facing_from_lower_across_sections(self) -> None:
        # 아랫칸은 섹션 0 의 y=15, 윗칸은 섹션 1 의 y=0 (=월드 y 16). 아랫칸 메타 3 = north, 윗칸 메타 8 = 경첩만.
        lower = build_numeric_section(0, {(2, 15, 2): (OAK_DOOR_ID, 3)})
        upper = build_numeric_section(1, {(2, 0, 2): (OAK_DOOR_ID, 8)})
        parsed = parse_via_nbt(build_numeric_chunk(0, 0, [lower, upper]))
        lower_entry = palette_entry_at(parsed.sections[0], 2, 15, 2)
        upper_entry = palette_entry_at(parsed.sections[1], 2, 0, 2)
        self.assertEqual((lower_entry.properties["half"], lower_entry.properties["facing"]), ("lower", "north"))
        self.assertEqual(upper_entry.name, "minecraft:oak_door")
        self.assertEqual((upper_entry.properties["half"], upper_entry.properties["facing"]), ("upper", "north"))

    def test_double_plant_upper_half_takes_kind_from_lower(self) -> None:
        # 175:2 = 큰 풀 아랫칸. 윗칸 메타 8 에는 종류가 없다(그대로 읽으면 해바라기).
        section = build_numeric_section(4, {(0, 0, 0): (DOUBLE_PLANT_ID, 2), (0, 1, 0): (DOUBLE_PLANT_ID, 8)})
        parsed = parse_via_nbt(build_numeric_chunk(0, 0, [section]))
        upper = palette_entry_at(parsed.sections[0], 0, 1, 0)
        self.assertEqual((upper.name, upper.properties), ("minecraft:tall_grass", {"half": "upper"}))

    def test_upper_half_without_lower_keeps_table_default(self) -> None:
        section = build_numeric_section(0, {(0, 5, 0): (OAK_DOOR_ID, 8)})
        upper = palette_entry_at(parse_via_nbt(build_numeric_chunk(0, 0, [section])).sections[0], 0, 5, 0)
        self.assertEqual(upper.properties["half"], "upper")

    def test_fix_upper_halves_does_not_touch_other_blocks(self) -> None:
        column = np.zeros((32, 16, 16), dtype=np.uint32)
        column[3, 0, 0] = (WOOL_ID << 4) | 8          # 메타 8 이지만 문/큰 꽃이 아님
        column[2, 0, 0] = (WOOL_ID << 4) | 1
        fixed = LegacyBlockTable.fix_upper_halves(column)
        self.assertTrue(np.array_equal(fixed, column))


class PaletteLegacyChunkTest(unittest.TestCase):
    # 서로 다른 21종 + 공기 = 22종 -> 5비트. 5비트에서는 항목 12, 25, ... 가 long 경계에 걸친다.
    COLORS = ["white", "orange", "magenta", "light_blue", "yellow", "lime", "pink", "gray",
              "light_gray", "cyan", "purple", "blue", "brown", "green", "red", "black"]
    BLOCKS = {(index % 16, 0, index // 16): (f"minecraft:{color}_wool", {}) for index, color in enumerate(COLORS)}
    BLOCKS.update({(index, 0, 1): (name, {}) for index, name in enumerate(
        ["minecraft:stone", "minecraft:dirt", "minecraft:sand", "minecraft:gravel", "minecraft:glass"])})
    BLOCKS[(12, 0, 0)] = ("minecraft:glass", {})   # 경계에 걸치는 인덱스 12 자리에 높은 팔레트 번호를 둔다

    def check_all_positions(self, data_version: int) -> None:
        section = build_palette_legacy_section(3, self.BLOCKS, data_version)
        parsed = parse_via_nbt(build_palette_legacy_chunk(1, 2, [section], data_version))
        self.assertEqual(parsed.source_format, FORMAT_PALETTE_LEGACY)
        decoded = parsed.sections[0]
        self.assertEqual(decoded.section_y, 3)
        for (x, y, z), (name, _) in self.BLOCKS.items():
            self.assertEqual(palette_name_at(decoded, x, y, z), name, f"DataVersion {data_version} ({x},{y},{z})")
        self.assertEqual(palette_name_at(decoded, 8, 8, 8), "minecraft:air")

    def test_1_13_spanning(self) -> None:
        self.check_all_positions(1631)

    def test_1_15_spanning(self) -> None:
        self.check_all_positions(2230)

    def test_1_16_non_spanning(self) -> None:
        self.check_all_positions(2586)

    def test_1_17_non_spanning(self) -> None:
        self.check_all_positions(2730)

    def test_spanning_data_is_not_readable_as_non_spanning(self) -> None:
        # 분기가 실제로 의미가 있는지: 5비트에서 spanning 은 320 long, non-spanning 은 342 long 이 필요하다.
        # DataVersion 만 1.16 으로 속이면 길이 검사에서 손상으로 판정되어야 한다 (엉뚱한 블록을 조용히 쓰지 않음).
        section = build_palette_legacy_section(0, self.BLOCKS, 2230)
        with self.assertRaises(ChunkFormatError):
            parse_via_nbt(build_palette_legacy_chunk(0, 0, [section], 2586))

    def test_properties_kept(self) -> None:
        stairs = ("minecraft:oak_stairs", {"facing": "west", "half": "bottom"})
        section = build_palette_legacy_section(0, {(0, 0, 0): stairs}, 1976)
        entry = palette_entry_at(parse_via_nbt(build_palette_legacy_chunk(0, 0, [section], 1976)).sections[0], 0, 0, 0)
        self.assertEqual(entry.properties, {"facing": "west", "half": "bottom"})

    def test_light_only_sections_are_skipped(self) -> None:
        sections = [{"Y": -1, "SkyLight": bytes(2048)},
                    build_palette_legacy_section(0, {(0, 0, 0): ("minecraft:stone", {})}, 2586),
                    {"Y": 16, "SkyLight": bytes(2048)}]
        parsed = parse_via_nbt(build_palette_legacy_chunk(0, 0, sections, 2586))
        self.assertEqual([section.section_y for section in parsed.sections], [0])

    def test_incomplete_status_returns_none(self) -> None:
        section = build_palette_legacy_section(0, {(0, 0, 0): ("minecraft:stone", {})}, 1976)
        self.assertIsNone(parse_via_nbt(build_palette_legacy_chunk(0, 0, [section], 1976, status="features")))
        self.assertIsNotNone(parse_via_nbt(build_palette_legacy_chunk(0, 0, [section], 1519, status="postprocessed")))
        self.assertIsNotNone(parse_via_nbt(build_palette_legacy_chunk(0, 0, [section], 2586, status="minecraft:full")))

    def test_detect_chunk_format(self) -> None:
        numeric = build_numeric_chunk(0, 0, [build_numeric_section(0, {})])
        palette = build_palette_legacy_chunk(0, 0, [build_palette_legacy_section(0, {}, 2586)], 2586)
        modern = build_chunk(0, 0, [build_section(0)])
        self.assertEqual(detect_chunk_format(numeric), FORMAT_NUMERIC_LEGACY)
        self.assertEqual(detect_chunk_format(palette), FORMAT_PALETTE_LEGACY)
        self.assertEqual(detect_chunk_format(modern), FORMAT_MODERN)
        self.assertEqual(detect_chunk_format(build_numeric_chunk(0, 0, [])), FORMAT_NUMERIC_LEGACY)


class ChooseYOffsetTest(unittest.TestCase):
    def test_level_data_version_decides(self) -> None:
        self.assertEqual(choose_y_offset(LevelInfo(data_version=3700), Counter())[0], MODERN_Y_OFFSET)
        self.assertEqual(choose_y_offset(LevelInfo(data_version=1343), Counter())[0], LEGACY_Y_OFFSET)
        # 1.18 로 연 세이브의 옛 청크도 마인크래프트 안에서는 같은 y 를 쓰므로 level.dat 이 우선한다
        self.assertEqual(choose_y_offset(LevelInfo(data_version=2860), Counter({FORMAT_NUMERIC_LEGACY: 8}))[0],
                         MODERN_Y_OFFSET)

    def test_chunk_formats_decide_without_data_version(self) -> None:
        offset, reason = choose_y_offset(LevelInfo(), Counter({FORMAT_NUMERIC_LEGACY: 8}))
        self.assertEqual(offset, LEGACY_Y_OFFSET)
        self.assertIn("1.18 미만", reason)
        self.assertEqual(choose_y_offset(LevelInfo(), Counter({FORMAT_MODERN: 3}))[0], MODERN_Y_OFFSET)
        self.assertEqual(choose_y_offset(LevelInfo(), Counter())[0], MODERN_Y_OFFSET)


class LegacyPipelineTest(PipelineTestCase):
    def test_auto_y_offset_puts_bedrock_at_voxelibre_floor(self) -> None:
        make_numeric_save(self.save, {(0, 0): {
            (0, 0, 0): (BEDROCK_ID, 0), (3, 64, 5): (WOOL_ID, 14), (15, 255, 15): (STONE_ID, 0),
        }})
        report = self.convert()
        self.assertEqual(report.options.y_offset, LEGACY_Y_OFFSET)
        self.assertTrue(report.y_offset_auto)
        nodes = read_world_nodes(report.output_dir)
        self.assertEqual(nodes[(0, -62, -1)][0], "mcl_core:bedrock")
        self.assertEqual(nodes[(3, 2, -6)][0], "mcl_wool:red")
        self.assertEqual(nodes[(15, 193, -16)][0], "mcl_core:stone")    # 최상단 y=255 -> 193 (mapgen_limit 안)
        self.assertEqual(len(nodes), 3)
        self.assertEqual(report.stats.chunks_by_format[FORMAT_NUMERIC_LEGACY], 1)

    def test_spawn_teleport_uses_legacy_offset(self) -> None:
        make_numeric_save(self.save, {(0, 0): {(0, 64, 0): (STONE_ID, 0)}}, spawn=(2046, 136, -2494))
        report = self.convert()
        self.assertEqual(report.luanti_spawn, (2046, 74, 2493))
        self.assertEqual(report.luanti_spawn, to_luanti_position(2046, 136, -2494, report.options))
        text = (report.output_dir / "CONVERSION_REPORT.txt").read_text(encoding="utf-8")
        self.assertIn("/teleport 2046 75 2493", text)
        self.assertIn("자동 선택", text)
        self.assertIn("1.2~1.12", text)

    def test_manual_y_offset_overrides_auto(self) -> None:
        make_numeric_save(self.save, {(0, 0): {(0, 0, 0): (BEDROCK_ID, 0)}})
        report = self.convert(y_offset=0)
        self.assertFalse(report.y_offset_auto)
        self.assertEqual(read_world_nodes(report.output_dir)[(0, 0, -1)][0], "mcl_core:bedrock")
        self.assertIn("(직접 지정)", (report.output_dir / "CONVERSION_REPORT.txt").read_text(encoding="utf-8"))

    def test_scan_reports_legacy_world_and_auto_offset(self) -> None:
        make_numeric_save(self.save, {(cx, 0): {(cx * 16, 64, 0): (STONE_ID, 0)} for cx in range(3)})
        scan = scan_world(self.save)
        self.assertTrue(scan.is_legacy_world)
        self.assertEqual(scan.auto_y_offset, LEGACY_Y_OFFSET)
        self.assertEqual(scan.peeked_formats[FORMAT_NUMERIC_LEGACY], 3)
        self.assertGreater(scan.estimated_blocks, 0)

    def test_unknown_mod_ids_become_stone_and_are_counted_per_id(self) -> None:
        make_numeric_save(self.save, {(0, 0): {
            (0, 64, 0): (300, 0), (1, 64, 0): (300, 5), (2, 64, 0): (1234, 0), (3, 64, 0): (STONE_ID, 0),
        }})
        report = self.convert()
        nodes = read_world_nodes(report.output_dir)
        self.assertEqual(nodes[(0, 2, -1)][0], "mcl_core:stone")
        self.assertEqual(report.stats.default_blocks[f"{UNKNOWN_BLOCK_PREFIX}300"], 2)
        self.assertEqual(report.stats.default_blocks[f"{UNKNOWN_BLOCK_PREFIX}1234"], 1)
        text = (report.output_dir / "CONVERSION_REPORT.txt").read_text(encoding="utf-8")
        self.assertIn("숫자 ID 표에 없는 블록", text)
        self.assertIn("ID 300: 2칸", text)

    def test_unpopulated_chunks_are_converted_and_counted(self) -> None:
        write_region_file(self.save / "region" / "r.0.0.mca", {
            (0, 0): build_numeric_chunk(0, 0, [build_numeric_section(4, {(0, 0, 0): (STONE_ID, 0)})], terrain_populated=0),
            (1, 0): build_numeric_chunk(1, 0, [build_numeric_section(4, {(0, 0, 0): (STONE_ID, 0)})]),
        })
        report = self.convert(world_name="unpopulated")
        self.assertEqual(report.stats.chunks_converted, 2)
        self.assertEqual(report.stats.chunks_unpopulated, 1)
        self.assertIn("TerrainPopulated=0", (report.output_dir / "CONVERSION_REPORT.txt").read_text(encoding="utf-8"))

    def test_palette_legacy_world_converts_with_orientation(self) -> None:
        sections = [build_palette_legacy_section(4, {
            (1, 0, 1): ("minecraft:oak_log", {"axis": "x"}),
            (2, 0, 1): ("minecraft:wall_sign", {"facing": "north"}),     # 1.13 이름 -> 별칭 oak_wall_sign
            (3, 0, 1): ("minecraft:stone", {}),
        }, 1976)]
        write_region_file(self.save / "region" / "r.0.0.mca", {(0, 0): build_palette_legacy_chunk(0, 0, sections, 1976)})
        report = self.convert(world_name="palette")
        self.assertEqual(report.options.y_offset, LEGACY_Y_OFFSET)   # level.dat 없음 -> 청크 형식으로 판단
        nodes = read_world_nodes(report.output_dir)
        self.assertEqual(nodes[(1, 64 - 62, -2)], ("mcl_core:tree", 12))
        self.assertEqual(nodes[(2, 2, -2)], ("mcl_signs:wall_sign_oak", 5))
        self.assertEqual(nodes[(3, 2, -2)][0], "mcl_core:stone")

    def test_parallel_legacy_conversion_matches_serial(self) -> None:
        make_numeric_save(self.save, {(cx, cz): {(cx * 16 + 1, 70, cz * 16 + 2): (WOOL_ID, cx + cz),
                                                 (cx * 16, 0, cz * 16): (BEDROCK_ID, 0)}
                                      for cx in range(3) for cz in range(2)})
        serial = self.convert(world_name="serial", workers=1)
        parallel = self.convert(world_name="parallel", workers=2)
        self.assertEqual(read_world_nodes(serial.output_dir), read_world_nodes(parallel.output_dir))
        self.assertEqual(parallel.stats.chunks_converted, 6)

    def test_mixed_legacy_and_modern_world_uses_level_version(self) -> None:
        # 1.18+ 로 연 세이브(level.dat DataVersion 3700)에 업그레이드 안 된 옛 청크가 섞인 경우: +2 하나로 통일
        make_numeric_save(self.save, {(0, 0): {(0, 64, 0): (STONE_ID, 0)}}, level_data_version=3700)
        write_region_file(self.save / "region" / "r.1.0.mca", {(0, 0): build_chunk(
            32, 0, [build_section(4, {(0, 0, 0): ("minecraft:dirt", {})})])})
        report = convert_world(self.save, self.output, ConversionOptions())
        self.assertEqual(report.options.y_offset, MODERN_Y_OFFSET)
        nodes = read_world_nodes(report.output_dir)
        self.assertEqual(nodes[(0, 66, -1)][0], "mcl_core:stone")
        self.assertEqual(nodes[(512, 66, -1)][0], "mcl_core:dirt")


if __name__ == "__main__":
    unittest.main()
