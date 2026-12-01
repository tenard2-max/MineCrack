"""변환한 월드에서 플레이어를 세울 안전한 시작 위치를 찾는다. (ORD-030)

변환 결과(map.sqlite)를 다시 읽어서 정한다. 그래서 새로 변환할 때도, 이미 변환해 둔 월드를 고칠 때도
같은 로직을 쓴다.

찾는 순서 (DEC-056):
  1) 마인크래프트 스폰 기둥(x, z)에서 가장 높은 "공기가 아닌" 노드를 찾아 바로 위에 세운다.
  2) 그 기둥이 비었거나 위험(용암/불 등)하면 주변 SPAWN_SEARCH_RADIUS 칸 안에서 가까운 순으로 같은 검사를 한다.
  3) 그래도 없으면(또는 스폰 정보가 없으면) 변환된 영역의 중심에서 가까운 맵블록 기둥부터 차례로 검사한다.

y 는 플레이어 발 위치다. 지면 노드(맨 위 비공기)의 y + 1: 지면 윗면보다 0.5 칸 위에서 시작해 곧바로 내려앉는다.
(맨 위 비공기 노드이므로 그 위는 모두 공기라 머리가 박히지 않는다.)
"""

from __future__ import annotations

import sqlite3
from dataclasses import dataclass
from pathlib import Path
from typing import Iterator, Optional

import numpy as np

from .mapblock import BLOCK_SIZE, MapBlockData, deserialize_mapblock

START_CLEARANCE = 1                    # 시작 y = 지면 노드 y + 이 값
SPAWN_SEARCH_RADIUS = 8                # 스폰 기둥이 쓸 수 없을 때 주변을 찾는 반경(노드)
EMPTY_NODE_NAMES = frozenset({"air", "ignore"})
UNSAFE_SURFACE_MARKERS = ("lava", "fire", "magma", "cactus")   # 이 단어가 이름에 든 노드 위에는 세우지 않는다
MAX_CACHED_COLUMNS = 64
CENTER_DRY_SEARCH_COLUMNS = 200        # 중심 부근에서 마른 땅을 찾느라 검사할 맵블록 기둥 수의 상한

SOURCE_SPAWN = "spawn"                 # 마인크래프트 스폰 기둥 그대로
SOURCE_NEARBY = "nearby"               # 스폰 주변의 가까운 기둥
SOURCE_CENTER = "center"               # 변환 영역 중심 부근

SOURCE_DESCRIPTIONS = {
    SOURCE_SPAWN: "원래 스폰 기둥의 지면 위",
    SOURCE_NEARBY: "원래 스폰 기둥이 비어 있어 가까운 기둥의 지면 위",
    SOURCE_CENTER: "스폰 정보가 없거나 쓸 수 없어 변환 영역 중심 부근의 지면 위",
}


@dataclass(frozen=True)
class StartPosition:
    """플레이어를 세울 Luanti 노드 좌표(발 위치)와 그 이유."""

    x: int
    y: int
    z: int
    source: str
    surface_node: str      # 발 아래 노드 이름 (보고서/진단용)

    @property
    def description(self) -> str:
        return SOURCE_DESCRIPTIONS[self.source]


def _is_safe_surface(node_name: str) -> bool:
    return not any(marker in node_name for marker in UNSAFE_SURFACE_MARKERS)


class _ColumnReader:
    """맵블록 기둥(같은 x, z 의 모든 y)을 읽어 노드 기둥의 맨 위 비공기 노드를 찾는다. 최근 기둥만 캐시한다."""

    def __init__(self, connection: sqlite3.Connection) -> None:
        self._connection = connection
        self._cache: dict[tuple[int, int], list[tuple[int, MapBlockData]]] = {}

    def _blocks_top_down(self, block_x: int, block_z: int) -> list[tuple[int, MapBlockData]]:
        key = (block_x, block_z)
        if key not in self._cache:
            if len(self._cache) >= MAX_CACHED_COLUMNS:
                self._cache.clear()
            rows = self._connection.execute(
                "SELECT y, data FROM blocks WHERE x = ? AND z = ? ORDER BY y DESC", key
            ).fetchall()
            self._cache[key] = [(block_y, deserialize_mapblock(bytes(blob))) for block_y, blob in rows]
        return self._cache[key]

    def top_node(self, node_x: int, node_z: int) -> Optional[tuple[int, str]]:
        """(맨 위 비공기 노드의 y, 이름). 기둥이 비었으면 None."""
        block_x, local_x = divmod(node_x, BLOCK_SIZE)
        block_z, local_z = divmod(node_z, BLOCK_SIZE)
        start = local_z * BLOCK_SIZE * BLOCK_SIZE + local_x
        for block_y, block in self._blocks_top_down(block_x, block_z):
            column = block.param0[start:start + BLOCK_SIZE * BLOCK_SIZE:BLOCK_SIZE]   # local_y 0..15, 아래에서 위로
            empty_ids = [node_id for node_id, name in block.name_by_id.items() if name in EMPTY_NODE_NAMES]
            solid_indices = np.nonzero(~np.isin(column, empty_ids))[0]
            if solid_indices.size:
                local_y = int(solid_indices[-1])
                return block_y * BLOCK_SIZE + local_y, block.name_by_id[int(column[local_y])]
        return None


def _nearby_offsets(radius: int) -> list[tuple[int, int]]:
    """(0,0) 다음에 가까운 순서로 정렬한 반경 안의 오프셋 (거리가 같으면 x, z 순으로 고정)."""
    offsets = [(dx, dz) for dx in range(-radius, radius + 1) for dz in range(-radius, radius + 1)
               if dx * dx + dz * dz <= radius * radius]
    return sorted(offsets, key=lambda offset: (offset[0] ** 2 + offset[1] ** 2, offset[0], offset[1]))


def _center_block_columns(connection: sqlite3.Connection) -> list[tuple[int, int]]:
    """변환 영역 중심에서 가까운 순으로 정렬한 맵블록 기둥 (block_x, block_z)."""
    block_columns = connection.execute("SELECT DISTINCT x, z FROM blocks").fetchall()
    if not block_columns:
        return []
    center_x = (min(x for x, _ in block_columns) + max(x for x, _ in block_columns)) / 2
    center_z = (min(z for _, z in block_columns) + max(z for _, z in block_columns)) / 2
    return sorted(block_columns, key=lambda column: ((column[0] - center_x) ** 2 + (column[1] - center_z) ** 2,
                                                      column[0], column[1]))


# 맵블록 기둥 안의 노드 순서: 한가운데에서 가까운 순 (땅이 기둥 가장자리에만 있어도 찾도록 256칸 모두 후보)
_COLUMN_NODE_ORDER = sorted(
    ((local_x, local_z) for local_x in range(BLOCK_SIZE) for local_z in range(BLOCK_SIZE)),
    key=lambda local: ((local[0] - BLOCK_SIZE // 2) ** 2 + (local[1] - BLOCK_SIZE // 2) ** 2, local),
)


def _center_candidates(connection: sqlite3.Connection) -> Iterator[list[tuple[int, int]]]:
    """변환 영역 중심에서 가까운 맵블록 기둥마다, 그 기둥의 노드 좌표 후보 목록(한가운데 우선)을 낸다."""
    for block_x, block_z in _center_block_columns(connection):
        yield [(block_x * BLOCK_SIZE + local_x, block_z * BLOCK_SIZE + local_z) for local_x, local_z in _COLUMN_NODE_ORDER]


def find_start_position(map_database: Path, preferred_column: Optional[tuple[int, int]]) -> Optional[StartPosition]:
    """map.sqlite 를 읽기 전용으로 열어 시작 위치를 찾는다. 블록이 하나도 없으면 None.

    preferred_column: 우선 시도할 Luanti 노드 기둥 (x, z). 마인크래프트 스폰을 변환한 값. 없으면 None.
    """
    connection = sqlite3.connect(Path(map_database).resolve().as_uri() + "?mode=ro", uri=True)
    try:
        reader = _ColumnReader(connection)

        def usable_surface(node_x: int, node_z: int) -> Optional[tuple[int, str]]:
            top = reader.top_node(node_x, node_z)
            return top if top is not None and _is_safe_surface(top[1]) else None

        if preferred_column is not None:
            spawn_x, spawn_z = preferred_column
            for offset_x, offset_z in _nearby_offsets(SPAWN_SEARCH_RADIUS):
                top = usable_surface(spawn_x + offset_x, spawn_z + offset_z)
                if top is not None:
                    source = SOURCE_SPAWN if (offset_x, offset_z) == (0, 0) else SOURCE_NEARBY
                    return StartPosition(spawn_x + offset_x, top[0] + START_CLEARANCE, spawn_z + offset_z, source, top[1])

        # 중심 부근: 마른 땅을 우선한다. 가까운 CENTER_DRY_SEARCH_COLUMNS 개 기둥에 없으면 물 위라도 쓴다.
        first_wet: Optional[StartPosition] = None
        for checked, column_nodes in enumerate(_center_candidates(connection)):
            for node_x, node_z in column_nodes:
                top = usable_surface(node_x, node_z)
                if top is None:
                    continue
                candidate = StartPosition(node_x, top[0] + START_CLEARANCE, node_z, SOURCE_CENTER, top[1])
                if "water" not in top[1]:
                    return candidate
                first_wet = first_wet or candidate
            if checked + 1 >= CENTER_DRY_SEARCH_COLUMNS and first_wet is not None:
                break
        return first_wet
    finally:
        connection.close()
