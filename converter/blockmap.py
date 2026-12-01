"""마인크래프트 블록(이름 + 상태 속성) -> VoxeLibre 노드(이름 + param2) 변환.

대응표는 코드가 아니라 데이터 파일(block_map.json)로 분리했다. 이 모듈은 그 파일을 읽어
(1) 정확 매칭 표, (2) 색/나무 종류 같은 "가족(families)" 확장, (3) 구버전 이름 별칭,
(4) 대응이 없을 때의 규칙(fallback_rules)과 기본 노드(돌) 순서로 해석한다.

block_map.json 항목(spec) 형식:
    "minecraft:stone": "mcl_core:stone"                       # 문자열 = 노드 이름만
    "minecraft:oak_log": {"node": "mcl_core:tree", "kind": "axis"}
spec 필드:
    node    고정 노드 이름 ("air" 도 가능)
    param2  고정 param2 (기본 0)
    select  {"property": "lit", "values": {"true": "노드" 또는 spec}, "default": "노드"}
            -> 속성값으로 노드를 고른다. (예: 화로 lit, 이파리 persistent)
    index   {"property": "age", "nodes": [...]}  -> 정수 속성값으로 노드를 고른다. (범위를 넘으면 마지막 값)
    kind    방향/상태 해석기 이름 (아래 KIND_HANDLERS). param2 계산과 노드 접미사를 담당한다.

좌표계 요약 (DEC-039): Luanti z = -1 - 마인크래프트 z (거울상 방지), x 는 그대로.
따라서 방위 대응은 다음과 같다.   MC 북(-z) = Luanti +Z,  MC 남(+z) = Luanti -Z,  동/서는 동일.

한계 (문서화된 단순화):
    * 계단의 inner/outer 모서리 모양, 문의 경첩/열림, 울타리·유리판의 연결 상태, 선로 모양은 반영하지 않는다.
    * 물이 찬(waterlogged) 블록의 물은 버린다.
    * 원본 마인크래프트 상태를 그대로 보존하지 못하는 속성은 조용히 무시한다. (엣지 케이스: 로그에 집계하지 않음)
"""

from __future__ import annotations

import json
from collections import Counter
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable, Optional

AIR_NODE = "air"
DEFAULT_BLOCK_MAP_PATH = Path(__file__).resolve().parent / "block_map.json"

# MC 방위 -> Luanti facedir (블록의 "앞면"이 향하는 방향, 의자/상자/화로 같은 블록용)
#   facedir 0 = 앞면이 Luanti -Z 를 향함 = MC 남쪽. 1: MC 서쪽(-x), 2: MC 북쪽, 3: MC 동쪽.
FRONT_FACING_TO_FACEDIR = {"south": 0, "west": 1, "north": 2, "east": 3}
# 계단은 "높은 쪽(등받이)"이 향하는 방향이 facing 이다. (앞면 기준과 180도 다르다)
#   facedir 0 = 높은 쪽이 Luanti +Z = MC 북쪽.
STAIR_FACING_TO_FACEDIR = {"north": 0, "east": 1, "south": 2, "west": 3}
# wallmounted param2 = "지지하는 벽 쪽 방향". MC 의 facing 은 벽 반대쪽(튀어나온 쪽)을 가리킨다.
#   facing=north -> 벽은 남쪽(MC +z) = Luanti -Z -> param2 5
WALL_FACING_TO_WALLMOUNTED = {"north": 5, "south": 4, "east": 3, "west": 2}
# 원목 축 -> facedir. VoxeLibre 가 직접 쓰는 값 (mcl_util.rotate_axis: y=0, x=12, z=6)
AXIS_TO_FACEDIR = {"y": 0, "x": 12, "z": 6}

FACEDIR_UPSIDE_DOWN_OFFSET = 20


@dataclass(frozen=True)
class ResolvedBlock:
    """변환 결과: Luanti 노드 이름과 param2."""

    node_name: str
    param2: int = 0


class MatchKind:
    """대응표에서 어떻게 찾았는지 (보고서 집계용)."""

    AIR = "air"            # 공기 계열 (노드를 쓰지 않음)
    MAPPED = "mapped"      # 표/가족에서 정확히 대응
    RULE = "rule"          # fallback_rules 로 근사 대응
    DEFAULT = "default"    # 대응이 없어 기본 노드(돌)로 대체


class BlockMapError(ValueError):
    """block_map.json 의 형식이 잘못되었을 때."""


# ---------------------------------------------------------------------------
# kind 핸들러: (spec, node_name, properties) -> (node_name, param2)
# ---------------------------------------------------------------------------

def _kind_axis(spec: dict, node: str, props: dict[str, str]) -> tuple[str, int]:
    return node, AXIS_TO_FACEDIR.get(props.get("axis", "y"), 0)


def _kind_facing4(spec: dict, node: str, props: dict[str, str]) -> tuple[str, int]:
    return node, FRONT_FACING_TO_FACEDIR.get(props.get("facing", "south"), 0)


def _kind_stairs(spec: dict, node: str, props: dict[str, str]) -> tuple[str, int]:
    facedir = STAIR_FACING_TO_FACEDIR.get(props.get("facing", "north"), 0)
    if props.get("half") == "top":
        # 뒤집힌 계단: VoxeLibre 의 설치 코드와 같은 규칙 (20을 더하고 21<->23 교환)
        facedir += FACEDIR_UPSIDE_DOWN_OFFSET
        if facedir == 21:
            facedir = 23
        elif facedir == 23:
            facedir = 21
    return node, facedir


def _kind_slab(spec: dict, node: str, props: dict[str, str]) -> tuple[str, int]:
    slab_type = props.get("type", "bottom")
    if slab_type == "top":
        return node + "_top", 0
    if slab_type == "double":
        return node + "_double", 0
    return node, 0


def _kind_wall_facing(spec: dict, node: str, props: dict[str, str]) -> tuple[str, int]:
    return node, WALL_FACING_TO_WALLMOUNTED.get(props.get("facing", "north"), 0)


def _kind_door(spec: dict, node: str, props: dict[str, str]) -> tuple[str, int]:
    # 문은 아랫칸(_b_1)/윗칸(_t_1) 두 노드로 이루어진다. 경첩/열림 상태는 무시하고 닫힌 문으로 놓는다.
    suffix = "_t_1" if props.get("half") == "upper" else "_b_1"
    return node + suffix, FRONT_FACING_TO_FACEDIR.get(props.get("facing", "south"), 0)


def _kind_open_suffix(spec: dict, node: str, props: dict[str, str]) -> tuple[str, int]:
    # 울타리 문/다락문: open=true 면 "_open" 노드, 방향은 앞면 기준
    if props.get("open") == "true":
        node += "_open"
    return node, FRONT_FACING_TO_FACEDIR.get(props.get("facing", "south"), 0)


def _kind_bed(spec: dict, node: str, props: dict[str, str]) -> tuple[str, int]:
    suffix = "_top" if props.get("part") == "head" else "_bottom"
    return node + suffix, FRONT_FACING_TO_FACEDIR.get(props.get("facing", "south"), 0)


def _kind_liquid(spec: dict, node: str, props: dict[str, str]) -> tuple[str, int]:
    """물/용암: level 0 = 원천, 1~7 = 흐름(1이 원천 바로 옆), 8 이상 = 떨어지는 물.

    Luanti 흐름 노드의 param2 하위 3비트는 수위(7이 가장 높음), 0x08 은 낙하 플래그이다.
    """
    level = int(props.get("level", "0"))
    if level == 0:
        return node, 0
    flowing = spec.get("flowing")
    if not flowing:
        return node, 0
    if level >= 8:
        return flowing, 0x08 | 7
    return flowing, max(0, 8 - level)


_VINE_SIDE_TO_WALLMOUNTED = (("north", 4), ("east", 2), ("south", 5), ("west", 3), ("up", 0))


def _kind_vine(spec: dict, node: str, props: dict[str, str]) -> tuple[str, int]:
    # 덩굴은 한 노드에 한 방향만 표현할 수 있다. 붙어 있는 면 중 첫 번째를 고른다. (단순화)
    for side, wallmounted in _VINE_SIDE_TO_WALLMOUNTED:
        if props.get(side) == "true":
            return node, wallmounted
    return node, 0


KIND_HANDLERS: dict[str, Callable[[dict, str, dict[str, str]], tuple[str, int]]] = {
    "axis": _kind_axis,
    "facing4": _kind_facing4,
    "stairs": _kind_stairs,
    "slab": _kind_slab,
    "wall_facing": _kind_wall_facing,
    "door": _kind_door,
    "open_suffix": _kind_open_suffix,
    "bed": _kind_bed,
    "liquid": _kind_liquid,
    "vine": _kind_vine,
}


# ---------------------------------------------------------------------------
# 대응표
# ---------------------------------------------------------------------------

def _normalize_spec(raw: Any) -> dict[str, Any]:
    """문자열 단축 표기를 dict spec 으로 바꾼다."""
    if isinstance(raw, str):
        return {"node": raw}
    if isinstance(raw, dict):
        return raw
    raise BlockMapError(f"spec 은 문자열 또는 객체여야 합니다: {raw!r}")


def _format_value(value: Any, variant: dict[str, str]) -> Any:
    """spec 안의 모든 문자열에서 {필드} 자리표시자를 가족 변형 값으로 채운다."""
    if isinstance(value, str):
        return value.format(**variant)
    if isinstance(value, list):
        return [_format_value(item, variant) for item in value]
    if isinstance(value, dict):
        return {key: _format_value(item, variant) for key, item in value.items()}
    return value


class BlockMap:
    """블록 대응표. load() 로 만들고 resolve() 로 변환한다."""

    def __init__(self, data: dict[str, Any]) -> None:
        self.default_node: str = data.get("default_node", "mcl_core:stone")
        self.air_blocks: set[str] = set(data.get("air_blocks", []))
        self.aliases: dict[str, str] = dict(data.get("aliases", {}))
        self.fallback_rules: list[dict[str, str]] = list(data.get("fallback_rules", []))
        self._specs: dict[str, dict[str, Any]] = {}
        self._cache: dict[tuple[str, tuple], tuple[ResolvedBlock, str]] = {}

        for name, raw in data.get("blocks", {}).items():
            self._specs[name] = _normalize_spec(raw)
        for family in data.get("families", []):
            self._expand_family(family)
        self._validate()

    @classmethod
    def load(cls, path: Path = DEFAULT_BLOCK_MAP_PATH) -> "BlockMap":
        try:
            with open(path, "r", encoding="utf-8") as file:
                data = json.load(file)
        except json.JSONDecodeError as error:
            raise BlockMapError(f"{path} 를 JSON 으로 읽을 수 없습니다: {error}") from error
        return cls(data)

    # --- 구성 ---------------------------------------------------------------

    def _expand_family(self, family: dict[str, Any]) -> None:
        """가족(색 16종, 나무 종류 등)을 개별 항목으로 펼친다. 필드가 없는 변형/패턴 조합은 건너뛴다."""
        patterns = family.get("patterns", {})
        for variant in family.get("variants", []):
            for key_pattern, raw_spec in patterns.items():
                try:
                    key = key_pattern.format(**variant)
                    spec = _format_value(_normalize_spec(raw_spec), variant)
                except KeyError:
                    continue  # 이 변형에 필요한 필드가 없음 (예: 대나무에는 가죽 없음)
                self._specs.setdefault(key, spec)  # 명시 항목(blocks)이 가족보다 우선

    def _validate(self) -> None:
        for name, spec in self._specs.items():
            kind = spec.get("kind")
            if kind is not None and kind not in KIND_HANDLERS:
                raise BlockMapError(f"{name}: 알 수 없는 kind '{kind}'")
            if not any(field in spec for field in ("node", "select", "index")):
                raise BlockMapError(f"{name}: node/select/index 중 하나는 필요합니다")

    # --- 조회 ---------------------------------------------------------------

    def known_names(self) -> set[str]:
        """대응표에 정확히 등록된 마인크래프트 블록 이름 (공기 + 별칭 포함)."""
        return set(self._specs) | self.air_blocks | set(self.aliases)

    def target_nodes(self) -> set[str]:
        """대응표가 내놓을 수 있는 모든 Luanti 노드 이름 (접미사 변형까지 포함). 검증/테스트용."""
        nodes: set[str] = {self.default_node}
        for rule in self.fallback_rules:
            nodes.add(rule["node"])
        for spec in self._specs.values():
            nodes |= self._spec_nodes(spec)
        nodes.discard(AIR_NODE)
        return nodes

    def _spec_nodes(self, spec: dict[str, Any]) -> set[str]:
        bases: set[str] = set()
        if "node" in spec:
            bases.add(spec["node"])
        if "select" in spec:
            select = spec["select"]
            for value in list(select.get("values", {}).values()) + [select.get("default")]:
                if value is None:
                    continue
                bases |= self._spec_nodes(_normalize_spec(value))
        if "index" in spec:
            bases |= set(spec["index"]["nodes"])
        if spec.get("flowing"):
            bases.add(spec["flowing"])

        kind = spec.get("kind")
        suffixes = {
            "slab": ("", "_top", "_double"),
            "door": ("_b_1", "_t_1"),
            "open_suffix": ("", "_open"),
            "bed": ("_top", "_bottom"),
        }.get(kind, ("",))
        result = {base + suffix for base in bases if base != AIR_NODE for suffix in suffixes}
        if AIR_NODE in bases:
            result.add(AIR_NODE)
        return result

    def resolve(self, block_name: str, properties: Optional[dict[str, str]] = None) -> tuple[ResolvedBlock, str]:
        """블록 이름+속성을 (ResolvedBlock, MatchKind) 로 해석한다. 결과는 캐시된다."""
        properties = properties or {}
        cache_key = (block_name, tuple(sorted(properties.items())))
        cached = self._cache.get(cache_key)
        if cached is not None:
            return cached
        result = self._resolve_uncached(block_name, properties)
        self._cache[cache_key] = result
        return result

    def _resolve_uncached(self, block_name: str, properties: dict[str, str]) -> tuple[ResolvedBlock, str]:
        block_name = self.aliases.get(block_name, block_name)
        if block_name in self.air_blocks:
            return ResolvedBlock(AIR_NODE), MatchKind.AIR

        spec = self._specs.get(block_name)
        if spec is not None:
            node, param2 = self._apply_spec(spec, properties)
            kind = MatchKind.AIR if node == AIR_NODE else MatchKind.MAPPED
            return ResolvedBlock(node, param2), kind

        for rule in self.fallback_rules:
            if self._rule_matches(rule, block_name):
                return ResolvedBlock(rule["node"], int(rule.get("param2", 0))), MatchKind.RULE
        return ResolvedBlock(self.default_node), MatchKind.DEFAULT

    @staticmethod
    def _rule_matches(rule: dict[str, str], block_name: str) -> bool:
        match_type, text = rule["match"], rule["text"]
        if match_type == "suffix":
            return block_name.endswith(text)
        if match_type == "prefix":
            return block_name.startswith(text)
        if match_type == "contains":
            return text in block_name
        raise BlockMapError(f"알 수 없는 fallback 규칙 종류: {match_type}")

    def _apply_spec(self, spec: dict[str, Any], properties: dict[str, str]) -> tuple[str, int]:
        node = spec.get("node", AIR_NODE)
        param2 = int(spec.get("param2", 0))

        select = spec.get("select")
        if select is not None:
            chosen = select.get("values", {}).get(properties.get(select["property"], ""), select.get("default"))
            if chosen is not None:
                sub = _normalize_spec(chosen)
                node, sub_param2 = self._apply_spec(sub, properties)
                param2 = sub_param2 or param2

        index = spec.get("index")
        if index is not None:
            nodes = index["nodes"]
            try:
                position = int(properties.get(index["property"], "0"))
            except ValueError:
                position = 0
            node = nodes[max(0, min(position, len(nodes) - 1))]

        kind = spec.get("kind")
        if kind is not None and node != AIR_NODE:
            node, param2 = KIND_HANDLERS[kind](spec, node, properties)
        return node, param2

    # --- 보고 ---------------------------------------------------------------

    def coverage(self, minecraft_block_names: list[str]) -> dict[str, Any]:
        """주어진 마인크래프트 블록 이름 목록에 대한 대응 현황을 센다. (속성 없는 기본 상태 기준)"""
        counts: Counter[str] = Counter()
        unmapped: list[str] = []
        for name in minecraft_block_names:
            _, kind = self.resolve(name, {})
            counts[kind] += 1
            if kind in (MatchKind.DEFAULT, MatchKind.RULE):
                unmapped.append(name)
        return {"total": len(minecraft_block_names), "counts": dict(counts), "not_exact": sorted(unmapped)}
