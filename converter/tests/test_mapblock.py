"""Luanti 맵블록 직렬화 왕복 테스트와 바이트 배치 확인."""

import struct
import unittest

import numpy as np

from converter.mapblock import (
    FLAG_GENERATED, LIGHTING_INCOMPLETE, SERIALIZATION_VERSION_ZLIB, SERIALIZATION_VERSION_ZSTD,
    MapBlockData, MapBlockError, deserialize_mapblock, node_index, serialize_mapblock, zstd_available,
)


def make_block() -> MapBlockData:
    param0 = np.zeros(4096, dtype=np.uint16)
    param1 = np.zeros(4096, dtype=np.uint8)
    param2 = np.zeros(4096, dtype=np.uint8)
    param0[node_index(1, 2, 3)] = 7        # x=1, y=2, z=3
    param0[node_index(15, 15, 15)] = 300   # u16 상위 바이트가 쓰이는 id
    param2[node_index(1, 2, 3)] = 12
    param1[node_index(0, 0, 0)] = 0xEE
    names = {0: "air", 7: "mcl_core:stone", 300: "mcl_stairs:stair_wood"}
    return MapBlockData(param0, param1, param2, names, flags=FLAG_GENERATED | 0x01,
                        lighting_complete=LIGHTING_INCOMPLETE, timestamp=0xFFFFFFFF)


class MapBlockRoundTripTest(unittest.TestCase):
    def _check_round_trip(self, version: int) -> None:
        original = make_block()
        restored = deserialize_mapblock(serialize_mapblock(original, version))
        self.assertTrue(np.array_equal(original.param0, restored.param0))
        self.assertTrue(np.array_equal(original.param1, restored.param1))
        self.assertTrue(np.array_equal(original.param2, restored.param2))
        self.assertEqual(restored.flags, original.flags)
        self.assertEqual(restored.lighting_complete, original.lighting_complete)
        self.assertEqual(restored.timestamp, original.timestamp)
        self.assertEqual(restored.node_name_at(1, 2, 3), "mcl_core:stone")
        self.assertEqual(restored.node_name_at(15, 15, 15), "mcl_stairs:stair_wood")
        self.assertEqual(restored.node_name_at(8, 8, 8), "air")
        self.assertEqual(int(restored.param2[node_index(1, 2, 3)]), 12)

    def test_round_trip_version_28_zlib(self) -> None:
        self._check_round_trip(SERIALIZATION_VERSION_ZLIB)

    @unittest.skipUnless(zstd_available(), "zstd 백엔드가 없음")
    def test_round_trip_version_29_zstd(self) -> None:
        self._check_round_trip(SERIALIZATION_VERSION_ZSTD)

    def test_only_used_ids_are_written_to_the_name_mapping(self) -> None:
        block = make_block()
        block.name_by_id[999] = "mcl_core:never_used"
        restored = deserialize_mapblock(serialize_mapblock(block, SERIALIZATION_VERSION_ZLIB))
        self.assertNotIn(999, restored.name_by_id)
        self.assertEqual(set(restored.name_by_id), {0, 7, 300})

    def test_air_only_block_is_tiny(self) -> None:
        block = MapBlockData(np.zeros(4096, np.uint16), np.zeros(4096, np.uint8), np.zeros(4096, np.uint8), {0: "air"})
        self.assertLess(len(serialize_mapblock(block)), 200)

    def test_version_byte_is_first(self) -> None:
        self.assertEqual(serialize_mapblock(make_block(), SERIALIZATION_VERSION_ZLIB)[0], 28)
        if zstd_available():
            self.assertEqual(serialize_mapblock(make_block(), SERIALIZATION_VERSION_ZSTD)[0], 29)

    def test_version_28_byte_layout(self) -> None:
        """world_format.md 의 v28 배치를 바이트 단위로 확인한다."""
        blob = serialize_mapblock(make_block(), SERIALIZATION_VERSION_ZLIB)
        version, flags, lighting, content_width, params_width = struct.unpack_from(">BBHBB", blob, 0)
        self.assertEqual((version, flags, lighting, content_width, params_width), (28, 0x09, 0xF000, 2, 2))

    def test_param0_is_big_endian_u16(self) -> None:
        import zlib
        blob = serialize_mapblock(make_block(), SERIALIZATION_VERSION_ZLIB)
        node_data = zlib.decompressobj().decompress(blob[6:])
        position = node_index(15, 15, 15)
        self.assertEqual(struct.unpack_from(">H", node_data, position * 2)[0], 300)
        self.assertEqual(node_data[8192 + node_index(0, 0, 0)], 0xEE)               # param1
        self.assertEqual(node_data[12288 + node_index(1, 2, 3)], 12)                # param2

    def test_node_index_order_is_z_y_x(self) -> None:
        self.assertEqual(node_index(1, 0, 0), 1)
        self.assertEqual(node_index(0, 1, 0), 16)
        self.assertEqual(node_index(0, 0, 1), 256)

    def test_invalid_input_is_rejected(self) -> None:
        with self.assertRaises(MapBlockError):
            deserialize_mapblock(b"")
        with self.assertRaises(MapBlockError):
            deserialize_mapblock(b"\x01abc")
        block = make_block()
        block.param0 = block.param0[:100]
        with self.assertRaises(MapBlockError):
            serialize_mapblock(block, SERIALIZATION_VERSION_ZLIB)
        with self.assertRaises(MapBlockError):
            serialize_mapblock(make_block(), 27)

    def test_missing_name_for_used_id_is_rejected(self) -> None:
        block = make_block()
        del block.name_by_id[7]
        with self.assertRaises(MapBlockError):
            serialize_mapblock(block, SERIALIZATION_VERSION_ZLIB)


if __name__ == "__main__":
    unittest.main()
