"""NBT(Named Binary Tag) 읽기/쓰기 - 표준 라이브러리만 사용한다.

설계 근거 (DEC-040):
  * 마인크래프트 NBT 는 구조가 단순(태그 13종)해서 외부 라이브러리 없이 직접 구현하는 편이
    의존성/라이선스 부담이 없고, 필요한 부분만 빠르게 읽을 수 있다.
  * 읽기 결과는 순수 파이썬 타입으로 돌려준다.
        Compound -> dict, List -> list, String -> str, Byte/Short/Int/Long -> int,
        Float/Double -> float, ByteArray -> bytes,
        IntArray -> array('i'), LongArray -> array('q')  (부호 있는 64비트)
    LongArray 를 array('q') 로 두면 numpy.frombuffer 로 복사 없이 바로 넘길 수 있다.
  * 쓰기(write_nbt)는 단위 테스트에서 합성 .mca 를 만들기 위한 용도이다.
    정수 태그 종류를 구분하려고 NbtByte/NbtShort/NbtInt/NbtLong 래퍼를 제공한다.

엣지 케이스:
  * 문자열은 Java "modified UTF-8" 이다. 블록 이름 같은 ASCII 는 문제없고,
    널 문자/보충 문자가 섞이면 errors="replace" 로 깨진 글자 대신 대체 문자를 쓴다.
  * 악의적/손상된 데이터를 막기 위해 중첩 깊이를 512 로 제한하고, 길이 값이 남은 바이트보다
    크면 NbtError 를 던진다.
"""

from __future__ import annotations

import gzip
import struct
import sys
import zlib
from array import array
from typing import Any

# --- 태그 종류 번호 (공식 NBT 사양) ---
TAG_END = 0
TAG_BYTE = 1
TAG_SHORT = 2
TAG_INT = 3
TAG_LONG = 4
TAG_FLOAT = 5
TAG_DOUBLE = 6
TAG_BYTE_ARRAY = 7
TAG_STRING = 8
TAG_LIST = 9
TAG_COMPOUND = 10
TAG_INT_ARRAY = 11
TAG_LONG_ARRAY = 12

MAX_NESTING_DEPTH = 512


class NbtError(ValueError):
    """NBT 데이터가 손상되었거나 지원하지 않는 형식일 때."""


# ---------------------------------------------------------------------------
# 읽기
# ---------------------------------------------------------------------------

class _Reader:
    """바이트 버퍼를 앞에서부터 읽는 작은 커서."""

    __slots__ = ("data", "offset")

    def __init__(self, data: bytes) -> None:
        self.data = data
        self.offset = 0

    def take(self, size: int) -> bytes:
        end = self.offset + size
        if size < 0 or end > len(self.data):
            raise NbtError(f"NBT 데이터가 예상보다 짧습니다 (offset={self.offset}, 필요={size})")
        chunk = self.data[self.offset:end]
        self.offset = end
        return chunk

    def unpack(self, fmt: struct.Struct) -> Any:
        end = self.offset + fmt.size
        if end > len(self.data):
            raise NbtError(f"NBT 데이터가 예상보다 짧습니다 (offset={self.offset})")
        value = fmt.unpack_from(self.data, self.offset)[0]
        self.offset = end
        return value


_BYTE = struct.Struct(">b")
_UBYTE = struct.Struct(">B")
_SHORT = struct.Struct(">h")
_USHORT = struct.Struct(">H")
_INT = struct.Struct(">i")
_LONG = struct.Struct(">q")
_FLOAT = struct.Struct(">f")
_DOUBLE = struct.Struct(">d")


def _read_string(reader: _Reader) -> str:
    length = reader.unpack(_USHORT)
    return reader.take(length).decode("utf-8", errors="replace")


def _read_array(reader: _Reader, typecode: str, item_size: int) -> array:
    """빅엔디언 정수 배열을 array 로 읽는다. (LongArray 가 크므로 한 번에 처리)"""
    count = reader.unpack(_INT)
    if count < 0:
        raise NbtError(f"배열 길이가 음수입니다: {count}")
    raw = reader.take(count * item_size)
    values = array(typecode)
    if values.itemsize != item_size:
        raise NbtError(f"이 플랫폼에서 array('{typecode}') 크기가 {values.itemsize}바이트라 지원하지 않습니다")
    values.frombytes(raw)
    if sys.byteorder == "little":
        values.byteswap()  # NBT 는 빅엔디언
    return values


def _read_payload(reader: _Reader, tag_type: int, depth: int) -> Any:
    if depth > MAX_NESTING_DEPTH:
        raise NbtError("NBT 중첩이 너무 깊습니다")
    if tag_type == TAG_BYTE:
        return reader.unpack(_BYTE)
    if tag_type == TAG_SHORT:
        return reader.unpack(_SHORT)
    if tag_type == TAG_INT:
        return reader.unpack(_INT)
    if tag_type == TAG_LONG:
        return reader.unpack(_LONG)
    if tag_type == TAG_FLOAT:
        return reader.unpack(_FLOAT)
    if tag_type == TAG_DOUBLE:
        return reader.unpack(_DOUBLE)
    if tag_type == TAG_BYTE_ARRAY:
        count = reader.unpack(_INT)
        if count < 0:
            raise NbtError(f"배열 길이가 음수입니다: {count}")
        return reader.take(count)
    if tag_type == TAG_STRING:
        return _read_string(reader)
    if tag_type == TAG_LIST:
        element_type = reader.unpack(_UBYTE)
        count = reader.unpack(_INT)
        if count < 0:
            raise NbtError(f"리스트 길이가 음수입니다: {count}")
        if element_type == TAG_END and count > 0:
            raise NbtError("요소 종류가 End 인데 길이가 0 이 아닌 리스트")
        return [_read_payload(reader, element_type, depth + 1) for _ in range(count)]
    if tag_type == TAG_COMPOUND:
        compound: dict[str, Any] = {}
        while True:
            child_type = reader.unpack(_UBYTE)
            if child_type == TAG_END:
                return compound
            name = _read_string(reader)
            compound[name] = _read_payload(reader, child_type, depth + 1)
    if tag_type == TAG_INT_ARRAY:
        return _read_array(reader, "i", 4)
    if tag_type == TAG_LONG_ARRAY:
        return _read_array(reader, "q", 8)
    raise NbtError(f"알 수 없는 NBT 태그 종류: {tag_type}")


def parse_nbt(data: bytes) -> tuple[str, dict[str, Any]]:
    """압축이 풀린 NBT 바이트를 읽어 (루트 이름, 루트 compound) 를 반환한다."""
    reader = _Reader(data)
    root_type = reader.unpack(_UBYTE)
    if root_type != TAG_COMPOUND:
        raise NbtError(f"루트 태그가 Compound 가 아닙니다 (종류={root_type})")
    root_name = _read_string(reader)
    return root_name, _read_payload(reader, TAG_COMPOUND, 0)


def parse_compressed_nbt(data: bytes) -> tuple[str, dict[str, Any]]:
    """gzip / zlib / 무압축을 자동 감지해서 NBT 를 읽는다. (level.dat 은 gzip)"""
    if data[:2] == b"\x1f\x8b":
        data = gzip.decompress(data)
    elif len(data) >= 2 and data[0] == 0x78 and (data[0] * 256 + data[1]) % 31 == 0:
        data = zlib.decompress(data)
    return parse_nbt(data)


# ---------------------------------------------------------------------------
# 쓰기 (테스트용 합성 데이터 생성)
# ---------------------------------------------------------------------------

class NbtByte(int):
    """Byte 태그로 쓰고 싶은 정수."""


class NbtShort(int):
    """Short 태그로 쓰고 싶은 정수."""


class NbtInt(int):
    """Int 태그로 쓰고 싶은 정수. (일반 int 도 Int 로 쓰이므로 명시용)"""


class NbtLong(int):
    """Long 태그로 쓰고 싶은 정수."""


class NbtFloat(float):
    """Float 태그로 쓰고 싶은 실수."""


class NbtIntArray(list):
    """IntArray 태그로 쓰고 싶은 정수 리스트."""


class NbtLongArray(list):
    """LongArray 태그로 쓰고 싶은 정수 리스트 (부호 있는 64비트 범위로 변환됨)."""


def _tag_type_of(value: Any) -> int:
    if isinstance(value, NbtByte):
        return TAG_BYTE
    if isinstance(value, NbtShort):
        return TAG_SHORT
    if isinstance(value, NbtLong):
        return TAG_LONG
    if isinstance(value, bool):
        return TAG_BYTE
    if isinstance(value, int):
        return TAG_INT
    if isinstance(value, NbtFloat):
        return TAG_FLOAT
    if isinstance(value, float):
        return TAG_DOUBLE
    if isinstance(value, str):
        return TAG_STRING
    if isinstance(value, (bytes, bytearray)):
        return TAG_BYTE_ARRAY
    if isinstance(value, NbtIntArray):
        return TAG_INT_ARRAY
    if isinstance(value, (NbtLongArray, array)):
        return TAG_LONG_ARRAY
    if isinstance(value, dict):
        return TAG_COMPOUND
    if isinstance(value, list):
        return TAG_LIST
    raise NbtError(f"NBT 로 쓸 수 없는 값: {type(value).__name__}")


def _write_string(out: bytearray, text: str) -> None:
    encoded = text.encode("utf-8")
    out += _USHORT.pack(len(encoded)) + encoded


def _write_payload(out: bytearray, value: Any, tag_type: int) -> None:
    if tag_type == TAG_BYTE:
        out += _BYTE.pack(int(value))
    elif tag_type == TAG_SHORT:
        out += _SHORT.pack(int(value))
    elif tag_type == TAG_INT:
        out += _INT.pack(int(value))
    elif tag_type == TAG_LONG:
        out += _LONG.pack(int(value))
    elif tag_type == TAG_FLOAT:
        out += _FLOAT.pack(float(value))
    elif tag_type == TAG_DOUBLE:
        out += _DOUBLE.pack(float(value))
    elif tag_type == TAG_BYTE_ARRAY:
        out += _INT.pack(len(value)) + bytes(value)
    elif tag_type == TAG_STRING:
        _write_string(out, value)
    elif tag_type == TAG_LIST:
        element_type = _tag_type_of(value[0]) if value else TAG_END
        out += _UBYTE.pack(element_type) + _INT.pack(len(value))
        for element in value:
            _write_payload(out, element, element_type)
    elif tag_type == TAG_COMPOUND:
        for name, child in value.items():
            child_type = _tag_type_of(child)
            out += _UBYTE.pack(child_type)
            _write_string(out, name)
            _write_payload(out, child, child_type)
        out += _UBYTE.pack(TAG_END)
    elif tag_type == TAG_INT_ARRAY:
        out += _INT.pack(len(value)) + struct.pack(f">{len(value)}i", *value)
    elif tag_type == TAG_LONG_ARRAY:
        # 부호 없는 값(0..2^64-1)이 들어와도 부호 있는 64비트로 감싸서 쓴다.
        signed = [item - (1 << 64) if item >= (1 << 63) else item for item in value]
        out += _INT.pack(len(signed)) + struct.pack(f">{len(signed)}q", *signed)
    else:
        raise NbtError(f"쓸 수 없는 태그 종류: {tag_type}")


def write_nbt(root: dict[str, Any], root_name: str = "") -> bytes:
    """compound 를 압축 없는 NBT 바이트로 직렬화한다."""
    out = bytearray()
    out += _UBYTE.pack(TAG_COMPOUND)
    _write_string(out, root_name)
    _write_payload(out, root, TAG_COMPOUND)
    return bytes(out)
