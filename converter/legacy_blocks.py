"""1.13 이전 숫자 블록(ID + 메타데이터) -> 1.13+ 블록 이름/상태 변환 ("flattening").

대응표는 legacy_blocks.json 이며 오픈소스 데이터(PrismarineJS/minecraft-data, MIT)를 build_legacy_blocks.py 로
가져와 만든 것이다. 손으로 만든 표가 아니다. (DEC-052)
1.13 이름으로 바꾼 뒤에는 1.18+ 세이브와 같은 blockmap.py / block_map.json 경로로 VoxeLibre 노드가 된다.

블록 키: 한 칸을 정수 하나로 다룬다.  key = (숫자 ID << 4) | 메타   (ID 12비트 + 메타 4비트 = 16비트)

이웃에 따라 상태가 정해지는 블록 (원본 메타에 정보가 없음):
    * 문 윗칸: 메타에 경첩/전원만 있고 방향/열림은 아랫칸에 있다. 표의 윗칸 항목은 방향이 늘 east 이므로
      아랫칸 상태에 half=upper 만 바꾼 상태를 쓴다. (UPPER_DOOR_FLAG 가 붙은 가상 키로 표현)
    * 큰 꽃/큰 풀(175) 윗칸: 메타에 종류가 없어 아랫칸의 종류를 쓴다.
    아랫칸이 없거나 다른 블록이면 표의 기본값을 그대로 쓴다.

표에 없는 숫자 ID(포지 모드 블록 등)는 "legacy:unknown_id_<ID>" 라는 이름이 되어 대응표의 기본 규칙(돌)으로
대체되고, 보고서에 ID별 개수가 집계된다. 표에 없는 메타는 같은 ID 의 메타 0(없으면 가장 작은 메타)으로 본다.
"""

from __future__ import annotations

import json
import re
from functools import lru_cache
from pathlib import Path
from typing import Any

import numpy as np

LEGACY_BLOCKS_PATH = Path(__file__).resolve().parent / "legacy_blocks.json"
UNKNOWN_BLOCK_PREFIX = "legacy:unknown_id_"

META_BITS = 4
META_MASK = 0x0F
UPPER_HALF_META_BIT = 0x08
# 16비트 키 바깥에 두는 표시: "문 윗칸이며, 키의 메타는 아랫칸의 메타이다"
UPPER_DOOR_FLAG = 1 << 16

# 1.12 의 문 블록 ID: 참나무, 철, 가문비, 자작, 정글, 아카시아, 짙은 참나무
DOOR_BLOCK_IDS = (64, 71, 193, 194, 195, 196, 197)
DOUBLE_PLANT_BLOCK_ID = 175

_STATE_PATTERN = re.compile(r"^([a-z0-9_:.\-]+)(?:\[(.*)\])?$")

BlockState = tuple[str, dict[str, str]]


def parse_block_state(text: str) -> BlockState:
    """'minecraft:oak_log[axis=y]' -> ('minecraft:oak_log', {'axis': 'y'})"""
    match = _STATE_PATTERN.match(text)
    if not match:
        raise ValueError(f"블록 상태 문자열 형식이 아닙니다: {text}")
    name, property_text = match.group(1), match.group(2)
    properties: dict[str, str] = {}
    if property_text:
        for pair in property_text.split(","):
            key, _, value = pair.partition("=")
            properties[key.strip()] = value.strip()
    return name, properties


def make_key(block_id: int, meta: int) -> int:
    return (block_id << META_BITS) | (meta & META_MASK)


class LegacyBlockTable:
    """숫자 블록 키 -> 1.13+ (이름, 속성). default_table() 로 공유 인스턴스를 얻는다."""

    def __init__(self, states_by_id: dict[int, dict[int, BlockState]]) -> None:
        self._states_by_id = states_by_id
        self._cache: dict[int, BlockState] = {}

    @classmethod
    def load(cls, path: Path = LEGACY_BLOCKS_PATH) -> "LegacyBlockTable":
        with open(path, "r", encoding="utf-8") as file:
            data: dict[str, Any] = json.load(file)
        states_by_id = {
            int(block_id): {int(meta): parse_block_state(state) for meta, state in metas.items()}
            for block_id, metas in data["blocks"].items()
        }
        return cls(states_by_id)

    def knows_id(self, block_id: int) -> bool:
        return block_id in self._states_by_id

    def state_for_key(self, key: int) -> BlockState:
        """블록 키(가상 키 포함) -> (이름, 속성). 반환된 속성 dict 는 공유되므로 고치지 말 것."""
        cached = self._cache.get(key)
        if cached is None:
            cached = self._resolve(key)
            self._cache[key] = cached
        return cached

    def _resolve(self, key: int) -> BlockState:
        block_id, meta = (key & 0xFFFF) >> META_BITS, key & META_MASK
        metas = self._states_by_id.get(block_id)
        if metas is None:
            return f"{UNKNOWN_BLOCK_PREFIX}{block_id}", {}
        name, properties = metas.get(meta) or metas.get(0) or metas[min(metas)]
        if key & UPPER_DOOR_FLAG:
            properties = dict(properties, half="upper")
        return name, properties

    @staticmethod
    def fix_upper_halves(column_keys: np.ndarray) -> np.ndarray:
        """[y][z][x] 블록 키 열에서 문/큰 꽃 윗칸의 상태를 아랫칸에서 가져온다. 새 배열(uint32)을 돌려준다.

        열은 섹션 경계를 넘어 위아래로 이어져 있어야 한다. (윗칸과 아랫칸이 다른 섹션에 있을 수 있음)
        """
        keys = column_keys.astype(np.uint32, copy=True)
        ids = keys >> META_BITS
        metas = keys & META_MASK
        below = np.zeros_like(keys)
        below[1:] = keys[:-1]
        below_ids = below >> META_BITS
        below_metas = below & META_MASK
        is_upper = (metas & UPPER_HALF_META_BIT) != 0
        below_is_lower = (below_ids == ids) & ((below_metas & UPPER_HALF_META_BIT) == 0)

        plant_upper = is_upper & below_is_lower & (ids == DOUBLE_PLANT_BLOCK_ID)
        keys = np.where(plant_upper, (ids << META_BITS) | UPPER_HALF_META_BIT | (below_metas & 0x07), keys)

        door_upper = is_upper & below_is_lower & np.isin(ids, DOOR_BLOCK_IDS)
        keys = np.where(door_upper, UPPER_DOOR_FLAG | (ids << META_BITS) | below_metas, keys)
        return keys.astype(np.uint32)


@lru_cache(maxsize=1)
def default_table() -> LegacyBlockTable:
    """프로세스마다 한 번만 읽는다. (병렬 변환 시 워커 프로세스마다 한 번)"""
    return LegacyBlockTable.load()
