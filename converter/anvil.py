"""Anvil(.mca) 리전 파일과 1.18+ 청크 구조 읽기.

리전 파일 구조 (32x32 청크 = 512x512 블록):
    [0x0000..0x0FFF] 위치 테이블: 1024개 x 4바이트 = (섹터 오프셋 3바이트 BE, 섹터 개수 1바이트)
    [0x1000..0x1FFF] 타임스탬프 테이블: 1024개 x 4바이트 BE (사용하지 않지만 읽어 둔다)
    이후 4096바이트 섹터들. 청크 한 개 = length(4바이트 BE, 압축 타입 1바이트 포함 길이)
                                   + 압축 타입(1바이트) + 압축된 NBT
    압축 타입: 1=gzip, 2=zlib, 3=무압축, 4=LZ4(1.20.5+, 미지원),
              +128 이면 데이터가 같은 폴더의 c.<x>.<z>.mcc 외부 파일에 있다.

청크 NBT (1.18+ / DataVersion >= 2825):
    루트에 DataVersion, Status, xPos, zPos, yPos, sections[ { Y, block_states{palette,data}, ... } ]
    block_states.data 는 LongArray 이며 1.16 이후 "긴 값 경계를 넘지 않는" 방식으로 패킹된다.
    팔레트 크기가 1 이면 data 가 없다.
1.18 미만("Level" 구조)은 감지해서 ChunkFormatError 로 명확히 알린다.

성능 메모:
    섹션 하나는 4096개 인덱스이다. 순수 파이썬 루프는 월드 전체에서 수억 번 돌게 되므로
    numpy 로 한 번에 비트 해제한다. (DEC-038)
"""

from __future__ import annotations

import gzip
import re
import struct
import zlib
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterator, Optional

import numpy as np

from .nbt import NbtError, parse_nbt

SECTOR_BYTES = 4096
HEADER_BYTES = 8192
CHUNKS_PER_REGION_SIDE = 32
SECTION_SIZE = 16
SECTION_BLOCK_COUNT = SECTION_SIZE ** 3  # 4096

# 1.18 에서 청크 구조가 바뀐 DataVersion. 이 값 이상이면 sections 가 루트에 있다.
MIN_SUPPORTED_DATA_VERSION = 2825

REGION_FILE_PATTERN = re.compile(r"^r\.(-?\d+)\.(-?\d+)\.mca$")


class RegionFormatError(ValueError):
    """리전 파일 구조가 손상되었거나 지원하지 않는 압축일 때."""


class ChunkFormatError(ValueError):
    """청크 NBT 구조가 예상과 다르거나 손상되었을 때."""


class UnsupportedVersionError(ChunkFormatError):
    """1.18 미만 형식("Level" 구조)처럼 이 변환기가 지원하지 않는 버전의 청크."""


# ---------------------------------------------------------------------------
# 리전 파일
# ---------------------------------------------------------------------------

def parse_region_file_name(path: Path) -> Optional[tuple[int, int]]:
    """'r.-1.2.mca' -> (-1, 2). 형식이 다르면 None."""
    match = REGION_FILE_PATTERN.match(path.name)
    if not match:
        return None
    return int(match.group(1)), int(match.group(2))


class RegionFile:
    """.mca 파일 하나. with 문으로 열고 청크를 필요할 때만 읽는다.

    파일 전체를 메모리에 올리지 않는다. (리전 파일은 수백 MB 가 될 수 있음)
    """

    def __init__(self, path: Path) -> None:
        self.path = Path(path)
        coordinates = parse_region_file_name(self.path)
        if coordinates is None:
            raise RegionFormatError(f"리전 파일 이름이 r.<x>.<z>.mca 형식이 아닙니다: {self.path.name}")
        self.region_x, self.region_z = coordinates
        self._file = None
        self._locations: list[tuple[int, int]] = [(0, 0)] * 1024  # (섹터 오프셋, 섹터 개수)
        self._timestamps: list[int] = [0] * 1024
        self._file_size = 0

    def __enter__(self) -> "RegionFile":
        self._file = open(self.path, "rb")
        self._file_size = self.path.stat().st_size
        self._read_header()
        return self

    def __exit__(self, *_exc) -> None:
        if self._file is not None:
            self._file.close()
            self._file = None

    def _read_header(self) -> None:
        # 빈 파일(0바이트)이나 헤더보다 짧은 파일은 "청크 없음"으로 취급한다.
        # (마인크래프트는 청크가 하나도 없는 리전 파일을 0바이트로 남기기도 한다.)
        if self._file_size < HEADER_BYTES:
            return
        header = self._file.read(HEADER_BYTES)
        for index in range(1024):
            entry = struct.unpack_from(">I", header, index * 4)[0]
            self._locations[index] = (entry >> 8, entry & 0xFF)
            self._timestamps[index] = struct.unpack_from(">I", header, SECTOR_BYTES + index * 4)[0]

    @staticmethod
    def _index(local_x: int, local_z: int) -> int:
        return (local_x & 31) + (local_z & 31) * 32

    def has_chunk(self, local_x: int, local_z: int) -> bool:
        offset, count = self._locations[self._index(local_x, local_z)]
        return offset != 0 and count != 0

    def present_chunks(self) -> list[tuple[int, int]]:
        """위치 테이블에 등록된 청크의 (local_x, local_z) 목록. 파일을 읽지 않으므로 매우 빠르다."""
        return [
            (index % 32, index // 32)
            for index, (offset, count) in enumerate(self._locations)
            if offset != 0 and count != 0
        ]

    def timestamp(self, local_x: int, local_z: int) -> int:
        return self._timestamps[self._index(local_x, local_z)]

    def read_chunk_nbt(self, local_x: int, local_z: int) -> Optional[dict[str, Any]]:
        """청크 NBT 루트 compound 를 반환한다. 청크가 없으면 None.

        손상된 청크는 RegionFormatError/NbtError 를 던진다. (호출자가 청크 단위로 건너뛰기 가능)
        """
        offset, count = self._locations[self._index(local_x, local_z)]
        if offset == 0 or count == 0:
            return None
        start = offset * SECTOR_BYTES
        if start + 5 > self._file_size:
            raise RegionFormatError(f"청크 위치가 파일 크기를 벗어났습니다 (섹터 {offset})")
        self._file.seek(start)
        length, compression = struct.unpack(">IB", self._file.read(5))
        if length < 1 or length - 1 > count * SECTOR_BYTES or start + 4 + length > self._file_size:
            raise RegionFormatError(f"청크 길이가 비정상입니다 (length={length}, 섹터 {offset}+{count})")
        payload = self._file.read(length - 1)

        if compression & 0x80:
            # 외부 파일(.mcc): 청크가 너무 커서 리전 파일 밖에 저장된 경우
            compression &= 0x7F
            chunk_x = self.region_x * 32 + (local_x & 31)
            chunk_z = self.region_z * 32 + (local_z & 31)
            external = self.path.parent / f"c.{chunk_x}.{chunk_z}.mcc"
            if not external.is_file():
                raise RegionFormatError(f"외부 청크 파일이 없습니다: {external.name}")
            payload = external.read_bytes()

        raw_nbt = _decompress_chunk_payload(payload, compression)
        _, root = parse_nbt(raw_nbt)
        return root


def _decompress_chunk_payload(payload: bytes, compression: int) -> bytes:
    if compression == 1:
        return gzip.decompress(payload)
    if compression == 2:
        return zlib.decompress(payload)
    if compression == 3:
        return payload
    if compression == 4:
        raise RegionFormatError(
            "LZ4 로 압축된 청크입니다 (1.20.5+ 에서 region-file-compression=lz4 로 설정한 세이브). "
            "server.properties 의 region-file-compression 을 deflate 로 바꾸고 서버에서 월드를 다시 저장한 뒤 변환하세요. "
            "(LZ4 지원은 외부 라이브러리가 필요해 이번 범위에서 제외)"
        )
    raise RegionFormatError(f"알 수 없는 청크 압축 타입: {compression}")


def list_region_files(world_dir: Path) -> list[Path]:
    """세이브 폴더의 region/*.mca 목록 (이름 정렬). 형식이 다른 파일은 무시한다."""
    region_dir = Path(world_dir) / "region"
    if not region_dir.is_dir():
        return []
    return sorted(
        path for path in region_dir.glob("*.mca") if parse_region_file_name(path) is not None
    )


# ---------------------------------------------------------------------------
# 청크 -> 섹션
# ---------------------------------------------------------------------------

@dataclass
class PaletteEntry:
    """팔레트 항목 하나: 블록 이름과 상태 속성."""

    name: str
    properties: dict[str, str]


@dataclass
class ChunkSection:
    """16x16x16 섹션. indices 는 [y][z][x] 순서의 팔레트 인덱스(uint16)이다."""

    section_y: int                       # 섹션 번호 (블록 y = section_y * 16 ...)
    palette: list[PaletteEntry]
    indices: np.ndarray                  # shape (16, 16, 16), dtype uint16


@dataclass
class ParsedChunk:
    chunk_x: int
    chunk_z: int
    data_version: int
    sections: list[ChunkSection]


def unpack_palette_indices(packed: np.ndarray, bits_per_entry: int, entry_count: int = SECTION_BLOCK_COUNT) -> np.ndarray:
    """1.16+ 방식(긴 값 경계를 넘지 않는) 비트 패킹을 풀어 uint16 배열로 반환한다.

    packed: uint64 배열 (NBT LongArray 를 그대로 reinterpret 한 것)
    한 개의 long 에 들어가는 항목 수 = 64 // bits. 남는 상위 비트는 사용하지 않는다.
    """
    if not 1 <= bits_per_entry <= 16:
        raise ChunkFormatError(f"지원하지 않는 비트 폭: {bits_per_entry}")
    entries_per_long = 64 // bits_per_entry
    required_longs = -(-entry_count // entries_per_long)  # 올림 나눗셈
    if packed.shape[0] < required_longs:
        raise ChunkFormatError(
            f"block_states.data 가 너무 짧습니다 (필요 {required_longs}, 실제 {packed.shape[0]}, bits={bits_per_entry})"
        )
    shifts = (np.arange(entries_per_long, dtype=np.uint64) * np.uint64(bits_per_entry))
    mask = np.uint64((1 << bits_per_entry) - 1)
    expanded = (packed[:required_longs, None] >> shifts[None, :]) & mask
    return expanded.reshape(-1)[:entry_count].astype(np.uint16)


def pack_palette_indices(indices: np.ndarray, bits_per_entry: int) -> list[int]:
    """unpack 의 역연산 (테스트용 합성 청크 생성). 부호 없는 값의 파이썬 정수 리스트를 반환한다."""
    entries_per_long = 64 // bits_per_entry
    values = [int(value) for value in indices.reshape(-1)]
    packed: list[int] = []
    for start in range(0, len(values), entries_per_long):
        word = 0
        for slot, value in enumerate(values[start:start + entries_per_long]):
            word |= value << (slot * bits_per_entry)
        packed.append(word)
    return packed


def palette_bits_per_entry(palette_size: int) -> int:
    """블록 상태 팔레트의 비트 폭. 마인크래프트는 최소 4비트를 쓴다."""
    return max(4, (palette_size - 1).bit_length())


def _parse_palette(raw_palette: list[dict[str, Any]]) -> list[PaletteEntry]:
    entries = []
    for raw in raw_palette:
        name = raw.get("Name")
        if not isinstance(name, str):
            raise ChunkFormatError("팔레트 항목에 Name 이 없습니다")
        properties = {str(key): str(value) for key, value in raw.get("Properties", {}).items()}
        entries.append(PaletteEntry(name=name, properties=properties))
    return entries


def _parse_section(raw_section: dict[str, Any]) -> Optional[ChunkSection]:
    """섹션 NBT -> ChunkSection. block_states 가 없는 섹션(조명 전용 -5/20 번 등)은 None."""
    block_states = raw_section.get("block_states")
    if not isinstance(block_states, dict) or "palette" not in block_states:
        return None
    palette = _parse_palette(block_states["palette"])
    if not palette:
        return None
    section_y = int(raw_section.get("Y", 0))

    if len(palette) == 1 or "data" not in block_states:
        # 한 종류로만 채워진 섹션: data 가 생략된다. (공기만 있는 섹션이 대부분 여기에 해당)
        indices = np.zeros((SECTION_SIZE, SECTION_SIZE, SECTION_SIZE), dtype=np.uint16)
        return ChunkSection(section_y, palette, indices)

    packed = np.frombuffer(block_states["data"], dtype=np.uint64)
    bits = palette_bits_per_entry(len(palette))
    flat = unpack_palette_indices(packed, bits)
    if int(flat.max()) >= len(palette):
        raise ChunkFormatError(f"팔레트 범위를 벗어난 인덱스 (섹션 Y={section_y})")
    # 마인크래프트 순서: index = y*256 + z*16 + x
    return ChunkSection(section_y, palette, flat.reshape(SECTION_SIZE, SECTION_SIZE, SECTION_SIZE))


def parse_chunk(root: dict[str, Any]) -> Optional[ParsedChunk]:
    """청크 루트 NBT 를 해석한다.

    반환: ParsedChunk, 또는 아직 완성되지 않은(월드 생성 중간 단계) 청크면 None.
    예외: 1.18 미만 구조이거나 필수 필드가 없으면 ChunkFormatError.
    """
    data_version = int(root.get("DataVersion", 0))
    if "Level" in root or (data_version and data_version < MIN_SUPPORTED_DATA_VERSION):
        raise UnsupportedVersionError(
            f"1.18 미만 형식의 청크입니다 (DataVersion={data_version or '없음'}). "
            "이 변환기는 1.18 이상(Anvil 새 구조)만 지원합니다. "
            "마인크래프트 1.18 이상으로 한 번 열어 저장하면 새 형식으로 업그레이드됩니다."
        )
    if "sections" not in root or "xPos" not in root or "zPos" not in root:
        raise ChunkFormatError("청크에 sections/xPos/zPos 가 없습니다 (알 수 없는 형식)")

    # 월드 생성 중간 단계 청크(noise, surface 등)는 지형이 덜 만들어졌으므로 건너뛴다.
    status = root.get("Status")
    if isinstance(status, str) and not status.endswith("full"):
        return None

    sections = []
    for raw_section in root["sections"]:
        section = _parse_section(raw_section)
        if section is not None:
            sections.append(section)
    return ParsedChunk(int(root["xPos"]), int(root["zPos"]), data_version, sections)


def iter_region_chunks(region: RegionFile) -> Iterator[tuple[int, int, Optional[dict[str, Any]]]]:
    """리전 안의 모든 청크 NBT 를 차례로 (local_x, local_z, root) 로 돌려준다."""
    for local_x, local_z in region.present_chunks():
        yield local_x, local_z, region.read_chunk_nbt(local_x, local_z)


__all__ = [
    "RegionFile", "RegionFormatError", "ChunkFormatError", "UnsupportedVersionError", "NbtError",
    "ParsedChunk", "ChunkSection", "PaletteEntry",
    "parse_chunk", "list_region_files", "parse_region_file_name",
    "unpack_palette_indices", "pack_palette_indices", "palette_bits_per_entry",
]
