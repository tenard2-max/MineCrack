"""NBT 파서/쓰기 단위 테스트."""

import gzip
import struct
import unittest
import zlib
from array import array

from converter.nbt import (
    NbtByte, NbtError, NbtFloat, NbtIntArray, NbtLong, NbtLongArray, NbtShort,
    parse_compressed_nbt, parse_nbt, write_nbt,
)


class NbtRoundTripTest(unittest.TestCase):
    def test_all_tag_types_round_trip(self) -> None:
        original = {
            "byte": NbtByte(-5),
            "short": NbtShort(-300),
            "int": 123456789,
            "long": NbtLong(-(1 << 62)),
            "float": NbtFloat(1.5),
            "double": 2.25,
            "text": "한글 minecraft:stone",
            "bytes": b"\x00\x01\xff",
            "ints": NbtIntArray([1, -2, 3]),
            "longs": NbtLongArray([0, -1, (1 << 63) - 1]),
            "list_of_ints": [1, 2, 3],
            "list_of_compounds": [{"a": 1}, {"a": 2}],
            "empty_list": [],
            "nested": {"inner": {"deep": NbtByte(1)}},
        }
        name, parsed = parse_nbt(write_nbt(original, "root"))
        self.assertEqual(name, "root")
        self.assertEqual(parsed["byte"], -5)
        self.assertEqual(parsed["short"], -300)
        self.assertEqual(parsed["int"], 123456789)
        self.assertEqual(parsed["long"], -(1 << 62))
        self.assertAlmostEqual(parsed["float"], 1.5)
        self.assertEqual(parsed["double"], 2.25)
        self.assertEqual(parsed["text"], "한글 minecraft:stone")
        self.assertEqual(parsed["bytes"], b"\x00\x01\xff")
        self.assertEqual(list(parsed["ints"]), [1, -2, 3])
        self.assertEqual(list(parsed["longs"]), [0, -1, (1 << 63) - 1])
        self.assertEqual(parsed["list_of_ints"], [1, 2, 3])
        self.assertEqual(parsed["list_of_compounds"], [{"a": 1}, {"a": 2}])
        self.assertEqual(parsed["empty_list"], [])
        self.assertEqual(parsed["nested"]["inner"]["deep"], 1)

    def test_long_array_is_big_endian_signed(self) -> None:
        # 0xFFFFFFFFFFFFFFFF 는 부호 있는 -1 로 읽혀야 한다 (비트 패킹 코드가 uint64 로 재해석함)
        data = write_nbt({"data": NbtLongArray([0xFFFFFFFFFFFFFFFF, 1])})
        _, parsed = parse_nbt(data)
        self.assertIsInstance(parsed["data"], array)
        self.assertEqual(list(parsed["data"]), [-1, 1])


class NbtCompressionTest(unittest.TestCase):
    def test_detects_gzip_zlib_and_plain(self) -> None:
        raw = write_nbt({"Data": {"LevelName": "x"}})
        for blob in (gzip.compress(raw), zlib.compress(raw), raw):
            _, parsed = parse_compressed_nbt(blob)
            self.assertEqual(parsed["Data"]["LevelName"], "x")


class NbtErrorTest(unittest.TestCase):
    def test_truncated_data_raises(self) -> None:
        data = write_nbt({"text": "abcdef"})
        with self.assertRaises(NbtError):
            parse_nbt(data[:-4])

    def test_root_must_be_compound(self) -> None:
        with self.assertRaises(NbtError):
            parse_nbt(b"\x09\x00\x00\x01\x00\x00\x00\x00")

    def test_unknown_tag_type_raises(self) -> None:
        # 루트 compound 안에 존재하지 않는 태그 종류 99
        data = b"\x0a\x00\x00" + b"\x63\x00\x01a"
        with self.assertRaises(NbtError):
            parse_nbt(data)

    def test_negative_array_length_raises(self) -> None:
        data = b"\x0a\x00\x00" + b"\x07\x00\x01a" + struct.pack(">i", -1)
        with self.assertRaises(NbtError):
            parse_nbt(data)

    def test_excessive_nesting_raises(self) -> None:
        # 중첩 compound 600단계
        data = bytearray(b"\x0a\x00\x00")
        for _ in range(600):
            data += b"\x0a\x00\x01a"
        with self.assertRaises(NbtError):
            parse_nbt(bytes(data))


if __name__ == "__main__":
    unittest.main()
