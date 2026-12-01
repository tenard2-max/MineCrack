"""테스트용 합성 마인크래프트 세이브 생성기.

실제 .mca 샘플이 없으므로, 변환기 입력과 같은 바이트 구조(리전 헤더, 압축, NBT, 비트 패킹)를
코드로 직접 만든다. 이 파일의 쓰기 코드는 변환기의 읽기 코드와 독립적으로 사양대로 작성했다.
(단 NBT 직렬화와 비트 패킹은 변환기 모듈의 쓰기 함수를 재사용한다 - 해당 함수들은 별도 단위 테스트로 검증)
"""

from __future__ import annotations

import gzip
import struct
import zlib
from pathlib import Path
from typing import Optional

import numpy as np

from converter.anvil import (
    NON_SPANNING_DATA_VERSION, SECTOR_BYTES, pack_palette_indices, pack_spanning_palette_indices, palette_bits_per_entry,
)
from converter.nbt import NbtByte, NbtInt, NbtIntArray, NbtLong, NbtLongArray, write_nbt

AIR = ("minecraft:air", {})


def build_section(
    section_y: int,
    blocks: Optional[dict] = None,
    fill: tuple = AIR,
) -> dict:
    """섹션 NBT 하나를 만든다.

    blocks: {(x, y, z): (블록이름, 속성dict)}  좌표는 섹션 안(0..15). 나머지 칸은 fill 로 채운다.
    """
    blocks = blocks or {}
    palette: list[tuple] = [fill]
    indices = np.zeros((16, 16, 16), dtype=np.uint16)  # [y][z][x]
    for (x, y, z), entry in blocks.items():
        if entry not in palette:
            palette.append(entry)
        indices[y, z, x] = palette.index(entry)

    block_states: dict = {
        "palette": [_palette_entry(name, properties) for name, properties in palette],
    }
    if len(palette) > 1:
        bits = palette_bits_per_entry(len(palette))
        block_states["data"] = NbtLongArray(pack_palette_indices(indices, bits))
    return {
        "Y": NbtByte(section_y),
        "block_states": block_states,
        "biomes": {"palette": ["minecraft:plains"]},
    }


def _palette_entry(name: str, properties: dict) -> dict:
    entry: dict = {"Name": name}
    if properties:
        entry["Properties"] = dict(properties)
    return entry


def build_chunk(
    chunk_x: int,
    chunk_z: int,
    sections: list,
    data_version: int = 3700,
    status: str = "minecraft:full",
) -> dict:
    """1.18+ 구조의 청크 루트 NBT."""
    return {
        "DataVersion": NbtInt(data_version),
        "xPos": NbtInt(chunk_x),
        "zPos": NbtInt(chunk_z),
        "yPos": NbtInt(-4),
        "Status": status,
        "LastUpdate": NbtLong(0),
        "sections": sections,
    }


def build_old_format_chunk(chunk_x: int, chunk_z: int) -> dict:
    """1.18 미만의 "Level" 구조 청크 (섹션 없음 = 블록 없음)."""
    return {
        "DataVersion": NbtInt(2586),
        "Level": {"xPos": NbtInt(chunk_x), "zPos": NbtInt(chunk_z), "Sections": []},
    }


def build_unsupported_chunk(chunk_x: int, chunk_z: int) -> dict:
    """Level 구조가 없는데 DataVersion 이 1.18 미만인, 해석할 수 없는 청크 (미지원 형식 테스트용)."""
    return {"DataVersion": NbtInt(2500), "xPos": NbtInt(chunk_x), "zPos": NbtInt(chunk_z), "sections": []}


# ---------------------------------------------------------------------------
# 1.18 미만 청크 (ORD-029)
# ---------------------------------------------------------------------------

def _pack_nibbles(values: np.ndarray) -> bytes:
    """4096개 니블 값 -> 2048바이트. 짝수 인덱스가 낮은 4비트 (마인크래프트 NibbleArray 와 같음)."""
    flat = values.reshape(-1).astype(np.uint8)
    return bytes((flat[0::2] & 0x0F) | ((flat[1::2] & 0x0F) << 4))


def build_numeric_section(section_y: int, blocks: dict) -> dict:
    """1.2~1.12 섹션. blocks: {(x, y, z): (숫자 ID, 메타)}  좌표는 섹션 안(0..15). ID 가 255 를 넘으면 Add 를 쓴다."""
    block_ids = np.zeros((16, 16, 16), dtype=np.uint16)   # [y][z][x]
    metas = np.zeros((16, 16, 16), dtype=np.uint8)
    for (x, y, z), (block_id, meta) in blocks.items():
        block_ids[y, z, x] = block_id
        metas[y, z, x] = meta
    section = {
        "Y": NbtByte(section_y),
        "Blocks": bytes((block_ids & 0xFF).astype(np.uint8).reshape(-1)),
        "Data": _pack_nibbles(metas),
        "SkyLight": bytes(2048),
        "BlockLight": bytes(2048),
    }
    if int(block_ids.max()) > 0xFF:
        section["Add"] = _pack_nibbles((block_ids >> 8).astype(np.uint8))
    return section


def build_numeric_chunk(chunk_x: int, chunk_z: int, sections: list, terrain_populated: int = 1,
                        data_version: Optional[int] = None) -> dict:
    """1.2~1.12 청크. data_version 이 None 이면 1.2~1.8 처럼 DataVersion 을 넣지 않는다."""
    root: dict = {"Level": {
        "xPos": NbtInt(chunk_x), "zPos": NbtInt(chunk_z), "LastUpdate": NbtLong(0),
        "TerrainPopulated": NbtByte(terrain_populated), "HeightMap": NbtIntArray([0] * 256),
        "Biomes": bytes(256), "Entities": [], "TileEntities": [], "Sections": sections,
    }}
    if data_version is not None:
        root["DataVersion"] = NbtInt(data_version)
    return root


def build_palette_legacy_section(section_y: int, blocks: dict, data_version: int, fill: tuple = AIR) -> dict:
    """1.13~1.17 섹션 (Palette + BlockStates). DataVersion 2529 미만이면 long 경계를 넘나드는 방식으로 패킹한다."""
    palette: list[tuple] = [fill]
    indices = np.zeros((16, 16, 16), dtype=np.uint16)
    for (x, y, z), entry in blocks.items():
        if entry not in palette:
            palette.append(entry)
        indices[y, z, x] = palette.index(entry)
    bits = palette_bits_per_entry(len(palette))
    pack = pack_palette_indices if data_version >= NON_SPANNING_DATA_VERSION else pack_spanning_palette_indices
    return {
        "Y": NbtByte(section_y),
        "Palette": [_palette_entry(name, properties) for name, properties in palette],
        "BlockStates": NbtLongArray(pack(indices, bits)),
        "SkyLight": bytes(2048),
    }


def build_palette_legacy_chunk(chunk_x: int, chunk_z: int, sections: list, data_version: int,
                               status: str = "full") -> dict:
    return {
        "DataVersion": NbtInt(data_version),
        "Level": {"xPos": NbtInt(chunk_x), "zPos": NbtInt(chunk_z), "Status": status, "Sections": sections},
    }


def make_numeric_save(world_dir: Path, chunk_blocks: dict, spawn: tuple = (0, 70, 0),
                      level_data_version: Optional[int] = None) -> Path:
    """1.2~1.12 세이브 폴더. chunk_blocks: {(chunk_x, chunk_z): {(world_x, world_y, world_z): (ID, 메타)}}, y 0..255.

    level.dat 에는 1.2~1.8 처럼 DataVersion 을 넣지 않는다. (level_data_version 을 주면 넣음)
    """
    chunks_by_region: dict = {}
    for (chunk_x, chunk_z), blocks in chunk_blocks.items():
        sections_blocks: dict = {}
        for (world_x, world_y, world_z), entry in blocks.items():
            sections_blocks.setdefault(world_y // 16, {})[(world_x % 16, world_y % 16, world_z % 16)] = entry
        sections = [build_numeric_section(sy, sections_blocks[sy]) for sy in sorted(sections_blocks)]
        chunks_by_region.setdefault((chunk_x // 32, chunk_z // 32), {})[(chunk_x % 32, chunk_z % 32)] = (
            build_numeric_chunk(chunk_x, chunk_z, sections))
    for (region_x, region_z), chunks in chunks_by_region.items():
        write_region_file(world_dir / "region" / f"r.{region_x}.{region_z}.mca", chunks)
    write_level_dat(world_dir, level_name="옛월드", spawn=spawn, data_version=level_data_version, version_name="")
    return world_dir


def write_region_file(path: Path, chunks: dict, compression: int = 2) -> None:
    """리전 파일을 쓴다. chunks: {(local_x, local_z): 청크 루트 NBT dict}.

    compression: 1=gzip, 2=zlib, 3=무압축
    """
    header = bytearray(SECTOR_BYTES * 2)
    body = bytearray()
    next_sector = 2
    for (local_x, local_z), root in chunks.items():
        raw = write_nbt(root)
        payload = _compress(raw, compression)
        record = struct.pack(">IB", len(payload) + 1, compression) + payload
        padded = record + b"\x00" * (-len(record) % SECTOR_BYTES)
        sector_count = len(padded) // SECTOR_BYTES

        index = local_x + local_z * 32
        struct.pack_into(">I", header, index * 4, (next_sector << 8) | sector_count)
        struct.pack_into(">I", header, SECTOR_BYTES + index * 4, 1700000000)
        body += padded
        next_sector += sector_count
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(bytes(header) + bytes(body))


def _compress(raw: bytes, compression: int) -> bytes:
    if compression == 1:
        return gzip.compress(raw)
    if compression == 2:
        return zlib.compress(raw)
    if compression == 3:
        return raw
    raise ValueError(compression)


def write_level_dat(world_dir: Path, level_name: str = "합성월드", seed: int = 12345,
                    spawn: tuple = (0, 70, 0), data_version: Optional[int] = 3700, version_name: str = "1.21") -> None:
    data: dict = {
        "LevelName": level_name,
        "SpawnX": NbtInt(spawn[0]),
        "SpawnY": NbtInt(spawn[1]),
        "SpawnZ": NbtInt(spawn[2]),
    }
    if data_version is not None:
        data["DataVersion"] = NbtInt(data_version)
        data["WorldGenSettings"] = {"seed": NbtLong(seed)}
    else:
        data["RandomSeed"] = NbtLong(seed)   # 1.16 이전 방식
    if version_name:
        data["Version"] = {"Name": version_name}
    root = {"Data": data}
    world_dir.mkdir(parents=True, exist_ok=True)
    (world_dir / "level.dat").write_bytes(gzip.compress(write_nbt(root, "")))


def make_save(
    world_dir: Path,
    chunk_blocks: dict,
    region: tuple = (0, 0),
    with_level: bool = True,
) -> Path:
    """작은 세이브 폴더를 만든다.

    chunk_blocks: {(chunk_x, chunk_z): {(world_x, world_y, world_z): (이름, 속성)}}
        월드 블록 좌표(마인크래프트 기준)로 지정한다. 청크마다 필요한 섹션만 만든다.
    """
    chunks_by_region: dict = {}
    for (chunk_x, chunk_z), blocks in chunk_blocks.items():
        sections_blocks: dict = {}
        for (world_x, world_y, world_z), entry in blocks.items():
            section_y = world_y // 16
            sections_blocks.setdefault(section_y, {})[(world_x % 16, world_y % 16, world_z % 16)] = entry
        sections = [build_section(sy, sections_blocks.get(sy)) for sy in range(-4, 20)]
        region_x, region_z = chunk_x // 32, chunk_z // 32
        chunks_by_region.setdefault((region_x, region_z), {})[(chunk_x % 32, chunk_z % 32)] = build_chunk(
            chunk_x, chunk_z, sections)
    for (region_x, region_z), chunks in chunks_by_region.items():
        write_region_file(world_dir / "region" / f"r.{region_x}.{region_z}.mca", chunks)
    if with_level:
        write_level_dat(world_dir)
    return world_dir
