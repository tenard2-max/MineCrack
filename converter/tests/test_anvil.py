"""Anvil(.mca) 읽기, 비트 패킹, 청크 해석 단위 테스트."""

import struct
import tempfile
import unittest
from pathlib import Path

import numpy as np

from converter.anvil import (
    ChunkFormatError, RegionFile, RegionFormatError, UnsupportedVersionError,
    pack_palette_indices, palette_bits_per_entry, parse_chunk, unpack_palette_indices,
)
from converter.nbt import parse_nbt, write_nbt
from converter.tests.synthetic import (
    build_chunk, build_old_format_chunk, build_section, write_region_file,
)

STONE = ("minecraft:stone", {})
DIRT = ("minecraft:dirt", {})


class BitPackingTest(unittest.TestCase):
    def test_bits_per_entry_minimum_is_four(self) -> None:
        self.assertEqual(palette_bits_per_entry(2), 4)
        self.assertEqual(palette_bits_per_entry(16), 4)
        self.assertEqual(palette_bits_per_entry(17), 5)
        self.assertEqual(palette_bits_per_entry(33), 6)
        self.assertEqual(palette_bits_per_entry(4097), 13)

    def test_unpack_known_vector_4_bits(self) -> None:
        # 4비트: long 하나에 16개. 값 0..15 를 낮은 비트부터 채운 long = 0xFEDCBA9876543210
        packed = np.array([0xFEDCBA9876543210] + [0] * 255, dtype=np.uint64)
        indices = unpack_palette_indices(packed, 4)
        self.assertEqual(indices[:16].tolist(), list(range(16)))
        self.assertEqual(int(indices[16:].sum()), 0)

    def test_values_never_span_long_boundaries(self) -> None:
        # 5비트: long 하나에 12개(60비트)만 쓰고 상위 4비트는 비운다 (1.16+ 방식)
        word = 0
        for slot in range(12):
            word |= (slot + 1) << (5 * slot)
        packed = np.array([word, 0x1F] + [0] * 340, dtype=np.uint64)
        indices = unpack_palette_indices(packed, 5)
        self.assertEqual(indices[:12].tolist(), list(range(1, 13)))
        self.assertEqual(int(indices[12]), 0x1F)  # 두 번째 long 의 첫 항목

    def test_round_trip_for_every_bit_width(self) -> None:
        rng = np.random.default_rng(1234)
        for bits in range(4, 14):
            values = rng.integers(0, 1 << bits, size=4096, dtype=np.uint16)
            packed_ints = pack_palette_indices(values, bits)
            packed = np.array(packed_ints, dtype=np.uint64)
            restored = unpack_palette_indices(packed, bits)
            self.assertTrue(np.array_equal(values, restored), f"bits={bits}")

    def test_too_short_data_raises(self) -> None:
        with self.assertRaises(ChunkFormatError):
            unpack_palette_indices(np.zeros(10, dtype=np.uint64), 4)


class RegionFileTest(unittest.TestCase):
    def setUp(self) -> None:
        self._temp = tempfile.TemporaryDirectory()
        self.addCleanup(self._temp.cleanup)
        self.directory = Path(self._temp.name)

    def _chunk(self, chunk_x: int, chunk_z: int) -> dict:
        sections = [build_section(0, {(1, 2, 3): STONE}), build_section(-4, {(0, 0, 0): DIRT})]
        return build_chunk(chunk_x, chunk_z, sections)

    def test_reads_chunk_with_each_compression(self) -> None:
        for compression in (1, 2, 3):
            path = self.directory / f"r.0.0.mca"
            write_region_file(path, {(5, 7): self._chunk(5, 7)}, compression=compression)
            with RegionFile(path) as region:
                self.assertEqual(region.present_chunks(), [(5, 7)])
                root = region.read_chunk_nbt(5, 7)
            self.assertEqual(root["xPos"], 5)
            self.assertEqual(root["zPos"], 7)

    def test_missing_chunk_returns_none(self) -> None:
        path = self.directory / "r.0.0.mca"
        write_region_file(path, {(0, 0): self._chunk(0, 0)})
        with RegionFile(path) as region:
            self.assertFalse(region.has_chunk(1, 1))
            self.assertIsNone(region.read_chunk_nbt(1, 1))

    def test_negative_region_coordinates_in_file_name(self) -> None:
        path = self.directory / "r.-1.-2.mca"
        write_region_file(path, {(31, 31): self._chunk(-1, -33)})
        with RegionFile(path) as region:
            self.assertEqual((region.region_x, region.region_z), (-1, -2))
            self.assertEqual(region.read_chunk_nbt(31, 31)["xPos"], -1)

    def test_empty_and_short_files_have_no_chunks(self) -> None:
        for size in (0, 100, 8191):
            path = self.directory / "r.0.0.mca"
            path.write_bytes(b"\x00" * size)
            with RegionFile(path) as region:
                self.assertEqual(region.present_chunks(), [])

    def test_timestamps_are_read(self) -> None:
        path = self.directory / "r.0.0.mca"
        write_region_file(path, {(2, 3): self._chunk(2, 3)})
        with RegionFile(path) as region:
            self.assertEqual(region.timestamp(2, 3), 1700000000)

    def test_lz4_is_reported_clearly(self) -> None:
        path = self.directory / "r.0.0.mca"
        write_region_file(path, {(0, 0): self._chunk(0, 0)}, compression=2)
        data = bytearray(path.read_bytes())
        data[8192 + 4] = 4  # 압축 타입 바이트를 LZ4(4) 로 바꾼다
        path.write_bytes(bytes(data))
        with RegionFile(path) as region, self.assertRaises(RegionFormatError) as context:
            region.read_chunk_nbt(0, 0)
        self.assertIn("LZ4", str(context.exception))

    def test_corrupt_length_is_rejected(self) -> None:
        path = self.directory / "r.0.0.mca"
        write_region_file(path, {(0, 0): self._chunk(0, 0)})
        data = bytearray(path.read_bytes())
        struct.pack_into(">I", data, 8192, 0x7FFFFFFF)
        path.write_bytes(bytes(data))
        with RegionFile(path) as region, self.assertRaises(RegionFormatError):
            region.read_chunk_nbt(0, 0)

    def test_bad_file_name_is_rejected(self) -> None:
        path = self.directory / "region.mca"
        path.write_bytes(b"")
        with self.assertRaises(RegionFormatError):
            RegionFile(path)

    def test_external_chunk_file(self) -> None:
        # 압축 타입에 128 을 더하면 데이터는 c.<x>.<z>.mcc 에 있다
        import zlib
        path = self.directory / "r.0.0.mca"
        write_region_file(path, {(1, 1): self._chunk(1, 1)})
        data = bytearray(path.read_bytes())
        data[8192 + 4] = 2 | 128
        # 리전 안의 본문은 비우고 외부 파일에 실제 데이터를 둔다
        (self.directory / "c.1.1.mcc").write_bytes(zlib.compress(write_nbt(self._chunk(1, 1))))
        path.write_bytes(bytes(data))
        with RegionFile(path) as region:
            self.assertEqual(region.read_chunk_nbt(1, 1)["xPos"], 1)


def parse_via_nbt(root: dict):
    """실제 흐름과 같게 NBT 바이트로 직렬화했다가 다시 읽은 뒤 청크를 해석한다. (LongArray 가 array 로 바뀜)"""
    _, parsed_root = parse_nbt(write_nbt(root))
    return parse_chunk(parsed_root)


class ParseChunkTest(unittest.TestCase):
    def test_sections_and_negative_y(self) -> None:
        sections = [
            build_section(-4, {(0, 0, 0): STONE, (15, 15, 15): DIRT}),
            build_section(19, {(3, 4, 5): STONE}),
        ]
        parsed = parse_via_nbt(build_chunk(2, -3, sections))
        self.assertEqual((parsed.chunk_x, parsed.chunk_z), (2, -3))
        self.assertEqual([section.section_y for section in parsed.sections], [-4, 19])
        bottom = parsed.sections[0]
        names = [entry.name for entry in bottom.palette]
        self.assertEqual(names[int(bottom.indices[0, 0, 0])], "minecraft:stone")
        self.assertEqual(names[int(bottom.indices[15, 15, 15])], "minecraft:dirt")
        self.assertEqual(names[int(bottom.indices[7, 7, 7])], "minecraft:air")

    def test_index_order_is_y_z_x(self) -> None:
        parsed = parse_via_nbt(build_chunk(0, 0, [build_section(0, {(1, 2, 3): STONE})]))
        section = parsed.sections[0]
        stone_index = [entry.name for entry in section.palette].index("minecraft:stone")
        self.assertEqual(int(section.indices[2, 3, 1]), stone_index)  # [y=2][z=3][x=1]
        self.assertEqual(int(np.count_nonzero(section.indices == stone_index)), 1)

    def test_single_palette_section_has_no_data(self) -> None:
        section = build_section(0, None)
        self.assertNotIn("data", section["block_states"])
        parsed = parse_via_nbt(build_chunk(0, 0, [section]))
        self.assertEqual(int(parsed.sections[0].indices.max()), 0)

    def test_properties_are_kept_as_strings(self) -> None:
        stairs = ("minecraft:oak_stairs", {"facing": "east", "half": "top"})
        parsed = parse_via_nbt(build_chunk(0, 0, [build_section(0, {(0, 0, 0): stairs})]))
        entry = [entry for entry in parsed.sections[0].palette if entry.name == "minecraft:oak_stairs"][0]
        self.assertEqual(entry.properties, {"facing": "east", "half": "top"})

    def test_large_palette_uses_more_bits(self) -> None:
        # 서로 다른 블록 40종 -> 6비트
        blocks = {(index % 16, index // 16, 0): (f"minecraft:block_{index}", {}) for index in range(40)}
        parsed = parse_via_nbt(build_chunk(0, 0, [build_section(0, blocks)]))
        section = parsed.sections[0]
        for (x, y, z), (name, _) in blocks.items():
            self.assertEqual(section.palette[int(section.indices[y, z, x])].name, name)

    def test_section_without_block_states_is_skipped(self) -> None:
        light_only = {"Y": 20}
        parsed = parse_via_nbt(build_chunk(0, 0, [light_only, build_section(0, {(0, 0, 0): STONE})]))
        self.assertEqual(len(parsed.sections), 1)

    def test_incomplete_status_returns_none(self) -> None:
        self.assertIsNone(parse_via_nbt(build_chunk(0, 0, [], status="minecraft:noise")))

    def test_old_format_chunk_is_read_as_legacy(self) -> None:
        # ORD-029 이전에는 거부했지만 이제 1.13~1.17 "Level" 구조로 읽는다 (섹션이 없으면 블록 없음)
        parsed = parse_via_nbt(build_old_format_chunk(3, 4))
        self.assertEqual((parsed.chunk_x, parsed.chunk_z, parsed.sections), (3, 4, []))
        self.assertEqual(parsed.source_format, "1.13~1.17")

    def test_old_data_version_without_level_is_unsupported(self) -> None:
        root = build_chunk(0, 0, [], data_version=2500)
        with self.assertRaises(UnsupportedVersionError):
            parse_via_nbt(root)

    def test_missing_required_fields_raise(self) -> None:
        with self.assertRaises(ChunkFormatError):
            parse_via_nbt({"DataVersion": 3700})


if __name__ == "__main__":
    unittest.main()
