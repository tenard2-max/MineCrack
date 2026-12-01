"""맵블록의 조명(param1)을 변환기가 직접 계산한다.

왜 필요한가:
    실측 결과(헤드리스 Luanti 5.18 + VoxeLibre), param1 을 0 으로 써 두면 엔진이 로드할 때 빛을 다시
    계산해 주지 않는다. (lighting_complete 를 "미완료"로 표시해도 마찬가지 — 이 플래그는 이웃 블록 경계의
    보정에만 쓰인다.) 그대로 두면 변환된 지형이 온통 어둡게 보이므로, 청크 열(16x16 x 전체 높이) 단위로
    햇빛과 인공 빛(횃불, 용암 등)을 계산해 param1 에 넣는다.

param1 비트 배치:  하위 4비트 = 낮(day) 뱅크, 상위 4비트 = 밤(night) 뱅크.
    * 낮 뱅크 = max(햇빛, 인공 빛),  밤 뱅크 = 인공 빛만.

알고리즘 (DEC-044):
    1. 햇빛: 열의 맨 위(하늘)에서 아래로, sunlight_propagates 노드를 만나는 동안 15.
       처음 막힌 노드(돌 등) 아래는 직접 햇빛이 닿지 않는다.
    2. 퍼짐: "이웃 빛 - 1" 을 light_propagates 노드로 전파하는 과정을 numpy 로 최대 14번 반복한다.
       (한 단계 = 6방향 이동 + 최댓값. 더 이상 바뀌지 않으면 일찍 끝낸다.)
    3. 청크 열 경계(동/서/남/북)는 이웃 청크를 모르므로 보정하지 못한다. 그래서 lighting_complete 의
       수평 6+6 비트를 "미완료"로 두어, 엔진이 두 블록이 모두 로드될 때 경계를 직접 보정하게 한다.
       (world_format.md 의 lighting_complete 설명.) 위/아래 방향은 열 전체를 한꺼번에 계산하므로 "완료".

한계 / 성능:
    * 열 가장자리 1~14칸의 빛은 이웃 청크의 영향이 반영되지 않고 엔진의 경계 보정에 맡긴다.
      (예: 청크 경계에 걸친 동굴 입구는 엔진이 보정하기 전까지 약간 어두울 수 있음.)
    * 열 하나당 수십 ms (numpy). 변환 전체 시간의 일부를 차지하므로 옵션으로 끌 수 있다.
    * 데이터 출처: converter/data/voxelibre_nodes.tsv 의 paramtype / sunlight_propagates / light_source 열.
      (VoxeLibre 가 실제로 등록한 값을 헤드리스 서버에서 덤프한 것이다.)
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Mapping, Optional

import numpy as np

DATA_PATH = Path(__file__).resolve().parent / "data" / "voxelibre_nodes.tsv"

MAX_LIGHT = 15
# 한 번에 빛이 퍼질 수 있는 최대 거리. (15 에서 1 씩 줄어 14 칸 가면 1)
MAX_SPREAD_STEPS = 14

# lighting_complete 비트 (world_format.md 의 비트 순서)
LIGHTING_NOTHING_BITS = 0xF000                       # 항상 켜 둔다 ("직접 햇빛 퍼짐 완료")
LIGHTING_VERTICAL_COMPLETE = 0x0400 | 0x0080 | 0x0010 | 0x0002  # night Y-, night Y+, day Y-, day Y+
LIGHTING_COLUMN_COMPUTED = LIGHTING_NOTHING_BITS | LIGHTING_VERTICAL_COMPLETE


@dataclass(frozen=True)
class NodeLight:
    """노드 하나의 조명 특성."""

    light_propagates: bool       # 빛이 통과/퍼질 수 있는가 (paramtype = "light")
    sunlight_propagates: bool    # 직접 햇빛이 위에서 아래로 감쇠 없이 통과하는가
    light_source: int            # 방출하는 인공 빛 (0~14)


# 표에 없는 노드(알 수 없는 이름)는 안전하게 "불투명, 빛 없음"으로 취급한다.
OPAQUE_NODE = NodeLight(False, False, 0)
AIR_LIGHT = NodeLight(True, True, 0)


class NodeLightTable:
    """노드 이름 -> NodeLight 표."""

    def __init__(self, entries: Mapping[str, NodeLight]) -> None:
        self._entries = dict(entries)
        self._entries.setdefault("air", AIR_LIGHT)

    @classmethod
    def load(cls, path: Optional[Path] = None) -> "NodeLightTable":
        entries: dict[str, NodeLight] = {}
        with open(path or DATA_PATH, encoding="utf-8") as file:
            for line in file:
                columns = line.rstrip("\n").split("\t")
                if len(columns) < 6:
                    continue  # 예전 형식(3열) 파일이면 조명 정보가 없으므로 건너뜀 -> 불투명 취급
                name, _, _, paramtype, sunlight, source = columns[:6]
                entries[name] = NodeLight(
                    light_propagates=(paramtype == "light"),
                    sunlight_propagates=(sunlight == "1"),
                    light_source=min(int(source), MAX_LIGHT - 1),
                )
        return cls(entries)

    def get(self, node_name: str) -> NodeLight:
        return self._entries.get(node_name, OPAQUE_NODE)

    def __len__(self) -> int:
        return len(self._entries)

    def arrays_for(self, name_by_id: Mapping[int, str]) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
        """노드 id 로 바로 인덱싱할 수 있는 (light_propagates, sunlight_propagates, light_source) 배열 3개."""
        size = max(name_by_id) + 1 if name_by_id else 1
        light_propagates = np.zeros(size, dtype=bool)
        sunlight_propagates = np.zeros(size, dtype=bool)
        light_source = np.zeros(size, dtype=np.uint8)
        for node_id, name in name_by_id.items():
            info = self.get(name)
            light_propagates[node_id] = info.light_propagates or info.sunlight_propagates
            sunlight_propagates[node_id] = info.sunlight_propagates
            light_source[node_id] = info.light_source
        return light_propagates, sunlight_propagates, light_source


def spread_light(light: np.ndarray, passable: np.ndarray, keep: np.ndarray) -> np.ndarray:
    """빛을 이웃으로 퍼뜨린다. light 는 (y, z, x) uint8 배열이며 제자리에서 갱신하고 반환한다.

    passable: 빛이 들어갈 수 있는 노드. keep: passable 은 아니지만 값을 유지할 노드(불투명한 광원).
    """
    writable = passable | keep
    for _ in range(MAX_SPREAD_STEPS):
        neighbor_best = np.zeros_like(light)
        for axis in range(3):
            # axis 방향으로 +1 / -1 칸 이동한 배열의 최댓값 (경계 밖은 0)
            low = [slice(None)] * 3
            high = [slice(None)] * 3
            low[axis] = slice(1, None)
            high[axis] = slice(None, -1)
            np.maximum(neighbor_best[tuple(low)], light[tuple(high)], out=neighbor_best[tuple(low)])
            np.maximum(neighbor_best[tuple(high)], light[tuple(low)], out=neighbor_best[tuple(high)])
        attenuated = np.maximum(neighbor_best, 1) - 1          # 이웃 - 1 (0 아래로는 내려가지 않음)
        candidate = np.where(passable, attenuated, 0).astype(np.uint8)
        updated = np.maximum(light, candidate)
        updated = np.where(writable, updated, 0).astype(np.uint8)
        if np.array_equal(updated, light):
            break
        light = updated
    return light


def compute_column_param1(
    column_param0: np.ndarray,
    name_by_id: Mapping[int, str],
    table: NodeLightTable,
) -> np.ndarray:
    """열 전체의 param1 을 계산한다.

    column_param0: (y, z, x) uint16 노드 id 열(맨 아래 y 부터). 반환: 같은 모양의 uint8 (day | night << 4).
    """
    light_propagates, sunlight_propagates, light_source = table.arrays_for(name_by_id)
    passable = light_propagates[column_param0]
    sun_passable = sunlight_propagates[column_param0]
    source_light = light_source[column_param0]

    # 1) 직접 햇빛: 위에서부터 처음 막힌 노드 전까지. (아래에서 위로 누적 OR 을 뒤집어 쓴다)
    blocked_from_above = np.logical_or.accumulate(~sun_passable[::-1], axis=0)[::-1]
    sunlit = sun_passable & ~blocked_from_above
    # 맨 위 노드부터 막혀 있으면 blocked_from_above 가 그 노드 위치부터 True 이므로 위 식으로 충분하다.

    keep_sources = (source_light > 0) & ~passable

    sun_light = spread_light(np.where(sunlit, MAX_LIGHT, 0).astype(np.uint8), passable, np.zeros_like(passable))
    if source_light.any():
        artificial = spread_light(source_light.astype(np.uint8), passable, keep_sources)
    else:
        artificial = np.zeros_like(sun_light)

    day = np.maximum(sun_light, artificial)
    return (day | (artificial << 4)).astype(np.uint8)
