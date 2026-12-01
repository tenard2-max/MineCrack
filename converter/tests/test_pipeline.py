"""변환 파이프라인 통합 테스트: 합성 세이브 -> 변환 -> map.sqlite 를 다시 읽어 좌표/노드/param2 검증."""

import sqlite3
import tempfile
import threading
import unittest
from pathlib import Path

from converter.mapblock import deserialize_mapblock
from converter.nbt import write_nbt
from converter.pipeline import (
    ConversionError, ConversionOptions, convert_world, render_report_text, scan_world, to_luanti_position,
)
from converter.tests.synthetic import (
    build_chunk, build_old_format_chunk, build_section, build_unsupported_chunk, make_save, write_region_file,
)

STONE = ("minecraft:stone", {})
BEDROCK = ("minecraft:bedrock", {})
DIRT = ("minecraft:dirt", {})


def read_world_nodes(world_dir: Path) -> dict:
    """변환 결과 map.sqlite 의 모든 공기 아닌 노드를 {(x,y,z): (이름, param2)} 로 읽는다."""
    nodes: dict = {}
    connection = sqlite3.connect(world_dir / "map.sqlite")
    try:
        for block_x, block_y, block_z, blob in connection.execute("SELECT x, y, z, data FROM blocks"):
            block = deserialize_mapblock(blob)
            for z in range(16):
                for y in range(16):
                    for x in range(16):
                        name = block.node_name_at(x, y, z)
                        if name != "air":
                            position = (block_x * 16 + x, block_y * 16 + y, block_z * 16 + z)
                            nodes[position] = (name, int(block.param2[z * 256 + y * 16 + x]))
    finally:
        connection.close()
    return nodes


def read_block_coordinates(world_dir: Path) -> set:
    connection = sqlite3.connect(world_dir / "map.sqlite")
    try:
        return {tuple(row) for row in connection.execute("SELECT x, y, z FROM blocks")}
    finally:
        connection.close()


class PipelineTestCase(unittest.TestCase):
    def setUp(self) -> None:
        self._temp = tempfile.TemporaryDirectory()
        self.addCleanup(self._temp.cleanup)
        self.root = Path(self._temp.name)
        self.save = self.root / "save"
        self.output = self.root / "out"

    def convert(self, **option_values):
        options = ConversionOptions(**option_values)
        return convert_world(self.save, self.output, options)


class CoordinateTransformTest(PipelineTestCase):
    def test_default_offsets_flip_z_and_shift_y(self) -> None:
        make_save(self.save, {(0, 0): {
            (3, 64, 5): STONE,
            (0, -64, 0): BEDROCK,
            (15, 319, 15): DIRT,
        }})
        report = self.convert()
        nodes = read_world_nodes(report.output_dir)
        # x 유지, y + 2, z -> -1 - z
        self.assertEqual(nodes[(3, 66, -6)][0], "mcl_core:stone")
        self.assertEqual(nodes[(0, -62, -1)][0], "mcl_core:bedrock")
        self.assertEqual(nodes[(15, 321, -16)][0], "mcl_core:dirt")
        self.assertEqual(len(nodes), 3)

    def test_to_luanti_position_matches_pipeline(self) -> None:
        options = ConversionOptions(y_offset=2)
        self.assertEqual(to_luanti_position(3, 64, 5, options), (3, 66, -6))
        self.assertEqual(to_luanti_position(-1, -64, -1, options), (-1, -62, 0))
        with self.assertRaises(ValueError):          # 자동(None)인 채로는 좌표를 계산할 수 없다
            to_luanti_position(0, 0, 0, ConversionOptions())

    def test_modern_world_gets_auto_offset_plus_two(self) -> None:
        make_save(self.save, {(0, 0): {(0, -64, 0): BEDROCK}})
        report = self.convert()
        self.assertEqual(report.options.y_offset, 2)
        self.assertTrue(report.y_offset_auto)

    def test_negative_chunks_land_on_the_right_blocks(self) -> None:
        make_save(self.save, {(-1, -1): {(-1, 70, -1): STONE, (-16, 70, -16): DIRT}})
        report = self.convert()
        nodes = read_world_nodes(report.output_dir)
        self.assertEqual(nodes[(-1, 72, 0)][0], "mcl_core:stone")      # z: -1 - (-1) = 0
        self.assertEqual(nodes[(-16, 72, 15)][0], "mcl_core:dirt")     # z: -1 - (-16) = 15

    def test_chunks_fill_aligned_mapblocks(self) -> None:
        # 청크(4, -2) 는 맵블록 x=4, z = -(-2) - 1 = 1 에 정확히 대응해야 한다
        make_save(self.save, {(4, -2): {(64, 10, -32): STONE}})
        report = self.convert()
        columns = {(x, z) for x, _, z in read_block_coordinates(report.output_dir)}
        self.assertEqual(columns, {(4, 1)})

    def test_y_offset_not_multiple_of_16_splits_sections_correctly(self) -> None:
        # 섹션 경계(y=15/16)를 사이에 둔 두 블록이 오프셋 2 에서 서로 다른 맵블록에 들어가고 값은 정확해야 한다
        make_save(self.save, {(0, 0): {(0, 15, 0): STONE, (0, 16, 0): DIRT, (0, 13, 0): DIRT, (0, 14, 0): STONE}})
        report = self.convert(y_offset=2)
        nodes = read_world_nodes(report.output_dir)
        self.assertEqual(nodes[(0, 17, -1)][0], "mcl_core:stone")
        self.assertEqual(nodes[(0, 18, -1)][0], "mcl_core:dirt")
        self.assertEqual(nodes[(0, 15, -1)][0], "mcl_core:dirt")
        self.assertEqual(nodes[(0, 16, -1)][0], "mcl_core:stone")

    def test_y_offset_zero_keeps_section_alignment(self) -> None:
        make_save(self.save, {(0, 0): {(0, 0, 0): STONE}})
        report = self.convert(y_offset=0)
        self.assertIn((0, 0, -1), read_block_coordinates(report.output_dir))
        self.assertEqual(read_world_nodes(report.output_dir)[(0, 0, -1)][0], "mcl_core:stone")

    def test_x_and_z_offsets(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}})
        report = self.convert(x_offset=32, z_offset=-16)
        nodes = read_world_nodes(report.output_dir)
        self.assertEqual(list(nodes), [(32, 66, -17)])

    def test_offsets_must_be_multiples_of_16(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}})
        with self.assertRaises(ConversionError):
            self.convert(x_offset=5)

    def test_chunk_outside_luanti_limits_is_skipped(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}})
        write_region_file(self.save / "region" / "r.100.0.mca", {(0, 0): build_chunk(
            3200, 0, [build_section(0, {(0, 0, 0): STONE})])})
        report = self.convert()
        self.assertEqual(report.stats.chunks_out_of_range, 1)
        self.assertEqual(report.stats.chunks_converted, 1)


class BlockStateConversionTest(PipelineTestCase):
    def test_orientation_properties_reach_param2(self) -> None:
        make_save(self.save, {(0, 0): {
            (1, 64, 1): ("minecraft:oak_log", {"axis": "x"}),
            (2, 64, 1): ("minecraft:oak_stairs", {"facing": "east", "half": "top", "shape": "straight"}),
            (3, 64, 1): ("minecraft:oak_slab", {"type": "top"}),
            (4, 64, 1): ("minecraft:wall_torch", {"facing": "north"}),
            (5, 64, 1): ("minecraft:water", {"level": "3"}),
        }})
        nodes = read_world_nodes(self.convert().output_dir)
        self.assertEqual(nodes[(1, 66, -2)], ("mcl_core:tree", 12))
        self.assertEqual(nodes[(2, 66, -2)], ("mcl_stairs:stair_wood", 23))
        self.assertEqual(nodes[(3, 66, -2)], ("mcl_stairs:slab_wood_top", 0))
        self.assertEqual(nodes[(4, 66, -2)], ("mcl_torches:torch_wall", 5))
        self.assertEqual(nodes[(5, 66, -2)], ("mcl_core:water_flowing", 5))

    def test_unmapped_blocks_become_stone_and_are_reported(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): ("minecraft:totally_new_block", {}),
                                       (1, 64, 0): ("minecraft:totally_new_block", {}),
                                       (2, 64, 0): ("minecraft:some_new_button", {})}})
        report = self.convert()
        nodes = read_world_nodes(report.output_dir)
        self.assertEqual(nodes[(0, 66, -1)][0], "mcl_core:stone")
        self.assertNotIn((2, 66, -1), nodes)  # _button 규칙 -> 공기
        self.assertEqual(report.stats.default_blocks["minecraft:totally_new_block"], 2)
        self.assertEqual(report.stats.rule_blocks["minecraft:some_new_button"], 1)
        text = (report.output_dir / "CONVERSION_REPORT.txt").read_text(encoding="utf-8")
        self.assertIn("minecraft:totally_new_block: 2칸", text)
        self.assertEqual(text, render_report_text(report))

    def test_many_block_types_in_one_section(self) -> None:
        blocks = {(index % 16, 64 + index // 16, 0): (f"minecraft:{name}", {})
                  for index, name in enumerate(["stone", "dirt", "sand", "gravel", "cobblestone", "glass"] * 7)}
        make_save(self.save, {(0, 0): blocks})
        nodes = read_world_nodes(self.convert().output_dir)
        self.assertEqual(len(nodes), len(blocks))
        self.assertEqual(nodes[(0, 66, -1)][0], "mcl_core:stone")
        self.assertEqual(nodes[(5, 66, -1)][0], "mcl_core:glass")


class WorldOutputTest(PipelineTestCase):
    def test_world_files_and_schema(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}})
        report = self.convert(world_name="내 월드: 시험")
        directory = report.output_dir
        self.assertEqual(directory.name, "내 월드_ 시험")  # 폴더 이름에 쓸 수 없는 ':' 는 '_' 로
        world_mt = (directory / "world.mt").read_text(encoding="utf-8")
        self.assertIn("gameid = VoxeLibre", world_mt)
        self.assertIn("world_name = 내 월드: 시험", world_mt)
        self.assertIn("backend = sqlite3", world_mt)
        map_meta = (directory / "map_meta.txt").read_text(encoding="utf-8")
        self.assertIn("mg_name = singlenode", map_meta)
        self.assertIn("seed = 12345", map_meta)
        self.assertTrue(map_meta.rstrip().endswith("[end_of_params]"))
        connection = sqlite3.connect(directory / "map.sqlite")
        try:
            columns = [row[1] for row in connection.execute("PRAGMA table_info(blocks)")]
            self.assertEqual(columns, ["x", "y", "z", "data"])
        finally:
            connection.close()

    def test_existing_output_folder_is_never_overwritten(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}})
        first = self.convert(world_name="same")
        second = self.convert(world_name="same")
        self.assertNotEqual(first.output_dir, second.output_dir)
        self.assertTrue((first.output_dir / "map.sqlite").is_file())
        self.assertTrue(second.output_dir.name.startswith("same_"))

    def test_world_name_falls_back_to_level_dat(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}})
        self.assertEqual(self.convert().output_dir.name, "합성월드")

    def test_air_blocks_option(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}})
        with_air = read_block_coordinates(self.convert(world_name="a").output_dir)
        without_air = read_block_coordinates(self.convert(world_name="b", write_air_blocks=False).output_dir)
        self.assertGreater(len(with_air), len(without_air))
        self.assertEqual(len(without_air), 1)

    def test_zlib_serialization_version_can_be_forced(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}})
        report = self.convert(serialization_version=28)
        connection = sqlite3.connect(report.output_dir / "map.sqlite")
        try:
            versions = {row[0][0] for row in connection.execute("SELECT data FROM blocks")}
        finally:
            connection.close()
        self.assertEqual(versions, {28})
        self.assertEqual(read_world_nodes(report.output_dir)[(0, 66, -1)][0], "mcl_core:stone")

    def test_spawn_is_converted_for_the_report(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}})
        report = self.convert()
        self.assertEqual(report.luanti_spawn, (0, 72, -1))
        text = (report.output_dir / "CONVERSION_REPORT.txt").read_text(encoding="utf-8")
        self.assertIn("/teleport 0 73 -1", text)


class RobustnessTest(PipelineTestCase):
    def test_world_without_region_folder_gives_clear_error(self) -> None:
        self.save.mkdir()
        with self.assertRaises(ConversionError) as context:
            scan_world(self.save)
        self.assertIn("region", str(context.exception))

    def test_missing_world_folder(self) -> None:
        with self.assertRaises(ConversionError):
            scan_world(self.root / "does_not_exist")

    def test_unreadable_world_is_rejected_before_conversion(self) -> None:
        write_region_file(self.save / "region" / "r.0.0.mca", {(0, 0): build_unsupported_chunk(0, 0)})
        with self.assertRaises(ConversionError) as context:
            scan_world(self.save)
        self.assertIn("해석할 수 없는 형식", str(context.exception))
        self.assertFalse(self.output.exists())

    def test_convert_without_scan_still_rejects_unreadable_world(self) -> None:
        # ORD-029: 사전 점검 없이 곧바로 변환해도 표본 점검이 실행되어 출력 폴더를 만들지 않아야 한다
        write_region_file(self.save / "region" / "r.0.0.mca", {(0, 0): build_unsupported_chunk(0, 0)})
        with self.assertRaises(ConversionError) as context:
            self.convert()
        self.assertIn("해석할 수 없는 형식", str(context.exception))
        self.assertFalse(self.output.exists())

    def test_old_world_without_blocks_creates_no_world(self) -> None:
        write_region_file(self.save / "region" / "r.0.0.mca", {(0, 0): build_old_format_chunk(0, 0)})
        with self.assertRaises(ConversionError) as context:
            self.convert(world_name="old")
        self.assertIn("0개", str(context.exception))
        self.assertFalse((self.output / "old").exists())

    def test_convert_with_unsampled_scan_still_checks(self) -> None:
        write_region_file(self.save / "region" / "r.0.0.mca", {(0, 0): build_unsupported_chunk(0, 0)})
        unsampled = scan_world(self.save, sample_size=0)
        with self.assertRaises(ConversionError):
            convert_world(self.save, self.output, ConversionOptions(), scan=unsampled)
        self.assertFalse(self.output.exists())

    def test_world_without_any_nodes_is_not_created(self) -> None:
        write_region_file(self.save / "region" / "r.0.0.mca", {
            (0, 0): build_chunk(0, 0, [build_section(sy) for sy in range(-4, 20)]),
            (1, 0): build_chunk(1, 0, [build_section(sy) for sy in range(-4, 20)]),
        })
        with self.assertRaises(ConversionError) as context:
            self.convert(world_name="empty")
        message = str(context.exception)
        self.assertIn("0개", message)
        self.assertIn("대처법", message)
        self.assertIn("공기뿐", message)
        self.assertFalse((self.output / "empty").exists())
        self.assertEqual(list(self.output.iterdir()), [])

    def test_empty_result_message_explains_each_reason(self) -> None:
        from converter.pipeline import ConversionStats, describe_empty_result
        stats = ConversionStats(chunks_unsupported=3, chunks_failed=1, chunks_incomplete=2)
        stats.record_error("r.0.0.mca[1,1]: zlib.error: bad data")
        message = describe_empty_result(stats)
        self.assertIn("미지원 형식 3", message)
        self.assertIn("zlib.error", message)
        self.assertIn("월드 생성이 끝나지 않은", message)

    def test_mixed_old_and_new_chunks(self) -> None:
        write_region_file(self.save / "region" / "r.0.0.mca", {
            (0, 0): build_chunk(0, 0, [build_section(0, {(0, 0, 0): STONE})]),
            (1, 0): build_old_format_chunk(1, 0),
            (2, 0): build_chunk(2, 0, [build_section(0, {(0, 0, 0): DIRT})], status="minecraft:noise"),
            (3, 0): build_unsupported_chunk(3, 0),
        })
        report = self.convert()
        stats = report.stats
        self.assertEqual((stats.chunks_converted, stats.chunks_empty, stats.chunks_unsupported, stats.chunks_incomplete),
                         (1, 1, 1, 1))
        self.assertEqual(stats.chunks_processed, 4)

    def test_corrupt_chunk_is_skipped_and_recorded(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}, (1, 0): {(16, 64, 0): STONE}})
        path = self.save / "region" / "r.0.0.mca"
        data = bytearray(path.read_bytes())
        # 두 번째 청크(local x=1)의 압축 데이터 한가운데를 망가뜨린다
        sector = int.from_bytes(data[4:8], "big") >> 8
        for offset in range(sector * 4096 + 10, sector * 4096 + 40):
            data[offset] = 0xAB
        path.write_bytes(bytes(data))
        report = self.convert()
        self.assertEqual(report.stats.chunks_failed, 1)
        self.assertEqual(report.stats.chunks_converted, 1)
        self.assertTrue(report.stats.errors)

    def test_empty_region_file_is_harmless(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}})
        (self.save / "region" / "r.1.0.mca").write_bytes(b"")
        report = self.convert()
        self.assertEqual(report.stats.chunks_converted, 1)

    def test_missing_level_dat_is_only_a_warning(self) -> None:
        make_save(self.save, {(0, 0): {(0, 64, 0): STONE}}, with_level=False)
        scan = scan_world(self.save)
        self.assertTrue(any("level.dat" in warning for warning in scan.warnings))
        report = self.convert(world_name="no_level")
        self.assertEqual(report.stats.chunks_converted, 1)

    def test_all_air_chunk_is_not_written(self) -> None:
        write_region_file(self.save / "region" / "r.0.0.mca", {
            (0, 0): build_chunk(0, 0, [build_section(sy) for sy in range(-4, 20)]),
            (1, 0): build_chunk(1, 0, [build_section(0, {(0, 0, 0): STONE})]),
        })
        report = self.convert()
        self.assertEqual((report.stats.chunks_empty, report.stats.chunks_converted), (1, 1))

    def test_cancel_removes_partial_world(self) -> None:
        # 취소는 작업 묶음(region 파일별 최대 32청크) 사이에서 확인하므로, region 파일 3개(= 작업 3개)를 만든다
        make_save(self.save, {(chunk_x, 0): {(chunk_x * 16, 64, 0): STONE} for chunk_x in (0, 32, 64)})
        cancel = threading.Event()

        def request_cancel_after_first_chunk(info) -> None:
            if info.chunks_done >= 1:
                cancel.set()

        options = ConversionOptions(world_name="cancelled")
        report = convert_world(self.save, self.output, options, progress=request_cancel_after_first_chunk, cancel=cancel)
        self.assertTrue(report.cancelled)
        self.assertFalse((self.output / "cancelled").exists())

    def test_progress_reaches_total(self) -> None:
        make_save(self.save, {(chunk_x, 0): {(chunk_x * 16, 64, 0): STONE} for chunk_x in range(5)})
        events = []
        convert_world(self.save, self.output, ConversionOptions(), progress=events.append)
        self.assertEqual(events[-1].chunks_done, 5)
        self.assertEqual(events[-1].chunks_total, 5)
        self.assertAlmostEqual(events[-1].fraction, 1.0)


class ScanTest(PipelineTestCase):
    def test_scan_counts_chunks_and_estimates(self) -> None:
        make_save(self.save, {(chunk_x, chunk_z): {(chunk_x * 16, 64, chunk_z * 16): STONE}
                              for chunk_x in range(3) for chunk_z in range(2)})
        scan = scan_world(self.save)
        self.assertEqual(scan.chunk_count, 6)
        self.assertGreater(scan.region_bytes, 8192)
        self.assertEqual(scan.sampled_chunks, 6)
        self.assertGreater(scan.estimated_blocks, 0)
        self.assertGreater(scan.estimated_bytes, 0)
        self.assertGreater(scan.estimated_seconds, 0)
        self.assertEqual(scan.level.level_name, "합성월드")
        self.assertEqual(scan.level.spawn, (0, 70, 0))

    def test_estimate_is_close_to_actual_size_for_uniform_world(self) -> None:
        make_save(self.save, {(chunk_x, 0): {(chunk_x * 16, 64, 0): STONE} for chunk_x in range(8)})
        scan = scan_world(self.save)
        report = convert_world(self.save, self.output, ConversionOptions(), scan=scan)
        self.assertEqual(scan.estimated_blocks, report.stats.blocks_written)


class ParallelTest(PipelineTestCase):
    def test_parallel_result_equals_serial_result(self) -> None:
        make_save(self.save, {(chunk_x, chunk_z): {(chunk_x * 16 + 1, 70, chunk_z * 16 + 2): STONE,
                                                   (chunk_x * 16 + 3, -60, chunk_z * 16 + 4): DIRT}
                              for chunk_x in range(4) for chunk_z in range(3)})
        serial = self.convert(world_name="serial", workers=1)
        parallel = self.convert(world_name="parallel", workers=2)
        self.assertEqual(read_world_nodes(serial.output_dir), read_world_nodes(parallel.output_dir))
        self.assertEqual(read_block_coordinates(serial.output_dir), read_block_coordinates(parallel.output_dir))
        self.assertEqual(parallel.stats.chunks_converted, 12)


if __name__ == "__main__":
    unittest.main()
