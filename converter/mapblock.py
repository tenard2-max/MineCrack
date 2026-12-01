"""Luanti 맵블록(16x16x16) 직렬화/역직렬화.

근거 문서: Luanti 설치 폴더의 doc/world_format.md ("MapBlock Serialization Format").

두 가지 직렬화 버전을 지원한다.
  * 29 (Luanti 5.5.0+): 버전 바이트를 뺀 나머지 전체를 zstd 로 압축한다.        <- 기본값
  * 28 (zlib):          노드 데이터와 메타데이터를 각각 zlib 으로 압축한다.     <- zstd 를 쓸 수 없을 때의 대안
    Luanti 는 예전 버전 블록도 읽을 수 있고(읽을 때 최신 형식으로 변환, 저장할 때 29 로 다시 씀),
    이것이 zstd 라이브러리 없이도 변환기가 동작하게 하는 안전망이다. (DEC-041)

zstd 구현 선택 순서: 파이썬 3.14+ 표준 라이브러리(compression.zstd) -> 서드파티 `zstandard`
(BSD-3-Clause) -> 둘 다 없으면 28(zlib)로 자동 하향.

블록 바이트 배치 (모두 빅엔디언):
    u8  version
    [v29: 이후 전체가 zstd 로 압축됨]
    u8  flags                    0x01 underground, 0x02 day_night_differs, 0x08 generated
    u16 lighting_complete
    u32 timestamp                (v29: 여기. v28: 맨 끝) 0xFFFFFFFF = 알 수 없음
    u8  name_id_mapping_version  항상 0   (v29: 여기. v28: 맨 끝)
    u16 count, [u16 id, u16 name_len, name]*count
    u8  content_width = 2
    u8  params_width  = 2
    u16 param0[4096], u8 param1[4096], u8 param2[4096]     (v28: 이 세 배열을 zlib 으로 묶음)
    node metadata: u8 version (0 = 비어 있음; v28 은 이것도 zlib)
    static objects: u8 version(0), u16 count(0)
    node timers: u8 length(10), u16 count(0)

노드 위치 인덱스: z*256 + y*16 + x  (이 모듈의 numpy 배열도 같은 1차원 순서를 쓴다)

엣지 케이스 / 한계:
    * 노드 메타데이터(상자 내용, 간판 글자)와 정적 오브젝트(엔티티)는 쓰지 않는다. -> 항상 빈 목록
    * param1(빛)은 0 으로 쓰고 lighting_complete 를 "미완료"로 표시해 Luanti 가 로드 후 다시 계산하게 한다.
"""

from __future__ import annotations

import struct
import zlib
from dataclasses import dataclass, field
from typing import Optional

import numpy as np

NODES_PER_BLOCK = 4096
BLOCK_SIZE = 16

SERIALIZATION_VERSION_ZSTD = 29
SERIALIZATION_VERSION_ZLIB = 28

FLAG_IS_UNDERGROUND = 0x01
FLAG_DAY_NIGHT_DIFFERS = 0x02
FLAG_GENERATED = 0x08

# 하위 12비트가 각 방향의 "빛 계산 완료" 플래그이고, 상위 4비트("nothing")는 항상 1 이어야 한다. (world_format.md)
LIGHTING_INCOMPLETE = 0xF000
LIGHTING_COMPLETE = 0xFFFF

TIMESTAMP_UNKNOWN = 0xFFFFFFFF


class MapBlockError(ValueError):
    """맵블록 바이트가 형식에 맞지 않을 때."""


# ---------------------------------------------------------------------------
# zstd 백엔드 선택
# ---------------------------------------------------------------------------

def _load_zstd_backend():
    """(compress, decompress) 함수 쌍을 반환한다. 사용할 수 없으면 None."""
    try:
        from compression import zstd as stdlib_zstd  # 파이썬 3.14+

        return stdlib_zstd.compress, stdlib_zstd.decompress
    except ImportError:
        pass
    try:
        import zstandard

        def compress(data: bytes) -> bytes:
            return zstandard.ZstdCompressor(level=3).compress(data)

        def decompress(data: bytes) -> bytes:
            # Luanti 가 스트리밍으로 쓴 프레임은 내용 크기가 없을 수 있어서 decompressobj 를 쓴다.
            return zstandard.ZstdDecompressor().decompressobj().decompress(data)

        return compress, decompress
    except ImportError:
        return None


_ZSTD_BACKEND = _load_zstd_backend()


def zstd_available() -> bool:
    return _ZSTD_BACKEND is not None


def best_serialization_version() -> int:
    """이 환경에서 쓸 수 있는 가장 높은 직렬화 버전."""
    return SERIALIZATION_VERSION_ZSTD if zstd_available() else SERIALIZATION_VERSION_ZLIB


def _zstd_compress(data: bytes) -> bytes:
    if _ZSTD_BACKEND is None:
        raise MapBlockError("zstd 를 사용할 수 없습니다 (파이썬 3.14+ 또는 zstandard 패키지 필요)")
    return _ZSTD_BACKEND[0](data)


def _zstd_decompress(data: bytes) -> bytes:
    if _ZSTD_BACKEND is None:
        raise MapBlockError("zstd 를 사용할 수 없습니다 (파이썬 3.14+ 또는 zstandard 패키지 필요)")
    return _ZSTD_BACKEND[1](data)


# ---------------------------------------------------------------------------
# 데이터 모델
# ---------------------------------------------------------------------------

@dataclass
class MapBlockData:
    """맵블록 하나의 내용. param0 의 값은 name_by_id 로 노드 이름에 대응한다."""

    param0: np.ndarray                      # shape (4096,), uint16
    param1: np.ndarray                      # shape (4096,), uint8
    param2: np.ndarray                      # shape (4096,), uint8
    name_by_id: dict[int, str]
    flags: int = FLAG_GENERATED
    lighting_complete: int = LIGHTING_INCOMPLETE
    timestamp: int = TIMESTAMP_UNKNOWN

    def node_name_at(self, x: int, y: int, z: int) -> str:
        return self.name_by_id[int(self.param0[z * 256 + y * 16 + x])]


def node_index(x: int, y: int, z: int) -> int:
    """블록 안 좌표(0..15) -> 1차원 인덱스."""
    return z * 256 + y * 16 + x


# ---------------------------------------------------------------------------
# 직렬화
# ---------------------------------------------------------------------------

def _build_name_mapping(block: MapBlockData) -> bytes:
    """블록에 실제로 쓰인 id 만 이름 매핑으로 기록한다. (공기뿐인 블록이면 항목 1개)"""
    used_ids = np.unique(block.param0)
    out = bytearray(struct.pack(">BH", 0, len(used_ids)))
    for content_id in used_ids:
        try:
            name = block.name_by_id[int(content_id)].encode("utf-8")
        except KeyError as error:
            raise MapBlockError(f"param0 에 이름이 없는 id 가 있습니다: {int(content_id)}") from error
        out += struct.pack(">HH", int(content_id), len(name)) + name
    return bytes(out)


def _node_data_bytes(block: MapBlockData) -> bytes:
    if block.param0.shape != (NODES_PER_BLOCK,) or block.param1.shape != (NODES_PER_BLOCK,) \
            or block.param2.shape != (NODES_PER_BLOCK,):
        raise MapBlockError("param0/1/2 배열은 각각 4096개여야 합니다")
    return (
        block.param0.astype(">u2").tobytes()
        + block.param1.astype(np.uint8).tobytes()
        + block.param2.astype(np.uint8).tobytes()
    )


_EMPTY_NODE_METADATA = b"\x00"                    # 버전 0 = 비어 있음
_EMPTY_STATIC_OBJECTS = struct.pack(">BH", 0, 0)  # 버전 0, 개수 0
_EMPTY_NODE_TIMERS = struct.pack(">BH", 10, 0)    # 타이머 1개 길이 10, 개수 0


def serialize_mapblock(block: MapBlockData, version: Optional[int] = None) -> bytes:
    """맵블록을 디스크 형식 바이트로 만든다. version 이 None 이면 쓸 수 있는 최고 버전."""
    if version is None:
        version = best_serialization_version()
    name_mapping = _build_name_mapping(block)
    node_data = _node_data_bytes(block)
    header = struct.pack(">BH", block.flags, block.lighting_complete)

    if version == SERIALIZATION_VERSION_ZSTD:
        body = (
            header
            + struct.pack(">I", block.timestamp)
            + name_mapping
            + struct.pack(">BB", 2, 2)
            + node_data
            + _EMPTY_NODE_METADATA
            + _EMPTY_STATIC_OBJECTS
            + _EMPTY_NODE_TIMERS
        )
        return bytes([version]) + _zstd_compress(body)

    if version == SERIALIZATION_VERSION_ZLIB:
        return (
            bytes([version])
            + header
            + struct.pack(">BB", 2, 2)
            + zlib.compress(node_data)
            + zlib.compress(_EMPTY_NODE_METADATA)
            + _EMPTY_STATIC_OBJECTS
            + struct.pack(">I", block.timestamp)
            + name_mapping
            + _EMPTY_NODE_TIMERS
        )

    raise MapBlockError(f"지원하지 않는 직렬화 버전: {version} (28 또는 29)")


# ---------------------------------------------------------------------------
# 역직렬화 (왕복 테스트 + 변환 결과 점검용)
# ---------------------------------------------------------------------------

class _Cursor:
    def __init__(self, data: bytes) -> None:
        self.data = data
        self.offset = 0

    def read(self, size: int) -> bytes:
        end = self.offset + size
        if end > len(self.data):
            raise MapBlockError("맵블록 데이터가 예상보다 짧습니다")
        chunk = self.data[self.offset:end]
        self.offset = end
        return chunk

    def unpack(self, fmt: str):
        size = struct.calcsize(fmt)
        return struct.unpack(fmt, self.read(size))


def _read_name_mapping(cursor: _Cursor) -> dict[int, str]:
    (mapping_version,) = cursor.unpack(">B")
    if mapping_version != 0:
        raise MapBlockError(f"알 수 없는 name-id mapping 버전: {mapping_version}")
    (count,) = cursor.unpack(">H")
    mapping: dict[int, str] = {}
    for _ in range(count):
        content_id, name_length = cursor.unpack(">HH")
        mapping[content_id] = cursor.read(name_length).decode("utf-8")
    return mapping


def _decode_node_data(raw: bytes) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    expected = NODES_PER_BLOCK * 4
    if len(raw) != expected:
        raise MapBlockError(f"노드 데이터 크기가 {expected} 바이트가 아닙니다: {len(raw)}")
    param0 = np.frombuffer(raw[:8192], dtype=">u2").astype(np.uint16)
    param1 = np.frombuffer(raw[8192:12288], dtype=np.uint8).copy()
    param2 = np.frombuffer(raw[12288:16384], dtype=np.uint8).copy()
    return param0, param1, param2


def _zlib_stream(cursor: _Cursor) -> bytes:
    """커서 위치에서 zlib 스트림 하나를 풀고, 소비한 만큼 커서를 전진시킨다."""
    decompressor = zlib.decompressobj()
    remaining = cursor.data[cursor.offset:]
    output = decompressor.decompress(remaining)
    if not decompressor.eof:
        raise MapBlockError("zlib 스트림이 끝나지 않았습니다")
    cursor.offset += len(remaining) - len(decompressor.unused_data)
    return output


def deserialize_mapblock(blob: bytes) -> MapBlockData:
    """serialize_mapblock 이 만든(혹은 Luanti 가 쓴 28/29 버전) 블록을 읽는다.

    노드 메타데이터/오브젝트/타이머 내용은 건너뛰고 읽지 않는다. (변환기는 쓰지 않으므로)
    """
    if not blob:
        raise MapBlockError("빈 데이터입니다")
    version = blob[0]

    if version == SERIALIZATION_VERSION_ZSTD:
        cursor = _Cursor(_zstd_decompress(blob[1:]))
        flags, lighting = cursor.unpack(">BH")
        (timestamp,) = cursor.unpack(">I")
        name_by_id = _read_name_mapping(cursor)
        content_width, params_width = cursor.unpack(">BB")
        _check_widths(content_width, params_width)
        param0, param1, param2 = _decode_node_data(cursor.read(NODES_PER_BLOCK * 4))
    elif version == SERIALIZATION_VERSION_ZLIB:
        cursor = _Cursor(blob[1:])
        flags, lighting = cursor.unpack(">BH")
        content_width, params_width = cursor.unpack(">BB")
        _check_widths(content_width, params_width)
        param0, param1, param2 = _decode_node_data(_zlib_stream(cursor))
        _zlib_stream(cursor)  # 노드 메타데이터 (내용은 읽지 않음)
        # 정적 오브젝트는 변환기가 항상 개수 0 으로 쓴다. 다른 값이면 건너뛸 수 없으므로 오류로 처리한다.
        static_version, static_count = cursor.unpack(">BH")
        if static_version != 0 or static_count != 0:
            raise MapBlockError("정적 오브젝트가 들어 있는 블록은 읽을 수 없습니다")
        (timestamp,) = cursor.unpack(">I")
        name_by_id = _read_name_mapping(cursor)
    else:
        raise MapBlockError(f"지원하지 않는 맵블록 버전: {version}")

    return MapBlockData(param0, param1, param2, name_by_id, flags, lighting, timestamp)


def _check_widths(content_width: int, params_width: int) -> None:
    if content_width != 2 or params_width != 2:
        raise MapBlockError(f"content_width/params_width 가 2/2 가 아닙니다: {content_width}/{params_width}")
