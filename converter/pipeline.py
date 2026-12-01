"""변환 파이프라인: 사전 계산(scan) -> 청크 변환 -> Luanti 월드 쓰기.

좌표 변환 (DEC-039):
    Luanti x = 마인크래프트 x                (+ x_offset)
    Luanti y = 마인크래프트 y + y_offset     (자동: 1.18+ 는 +2, 1.18 미만 세이브는 -62. 아래 참고)
    Luanti z = -1 - 마인크래프트 z            (+ z_offset)   <- 거울상 방지를 위해 z 를 뒤집는다.
    z 를 뒤집을 때 "-1 -" 를 쓰는 이유: 청크(16칸) 경계가 Luanti 맵블록 경계와 그대로 맞아떨어지기 때문이다.
    (0..15 -> -1..-16, 즉 맵블록 z = -1 한 개에 정확히 들어간다.)
    x_offset/z_offset 은 맵블록 정렬을 지키기 위해 16 의 배수만 허용한다. y_offset 은 자유롭지만
    16 의 배수가 아니면 마인크래프트 섹션 하나가 맵블록 2개에 걸쳐 쪼개져 들어간다(올바르게 처리됨).

Y 오프셋 자동 선택 (DEC-054): 어느 경우든 마인크래프트 바닥 베드록이 Luanti -62(VoxeLibre 오버월드 바닥)에 온다.
    1.18+ 세이브: 바닥 y=-64 -> +2  (높이 -64..319 -> -62..321)
    1.18 미만 세이브: 바닥 y=0 -> -62  (높이 0..255 -> -62..193)
    판단: level.dat 의 DataVersion 이 있으면 그것(2825 이상이면 1.18+)으로, 없으면 청크 몇 개의 형식으로 정한다.
    월드 전체에 한 값만 쓴다. (1.18 로 열었던 세이브의 옛 청크도 마인크래프트 안에서 같은 y 좌표를 쓰기 때문)

시작 위치 (DEC-056, ORD-030): 변환이 끝나면 방금 쓴 맵블록에서 스폰 기둥의 지면 위(startpoint.py)를 찾아
    players.sqlite 의 플레이어와 mod_storage.sqlite 의 VoxeLibre 월드 스폰에 기록한다(playerdb.py).
    기록하지 않으면 Luanti 가 새 플레이어를 변환 영역이 아닌 원점 허공에 놓아 첫 접속에 추락해 죽는다.

병렬 처리 (DEC-043): 청크 파싱/변환은 CPU 작업이라 GIL 때문에 스레드로는 빨라지지 않는다.
    workers > 1 이면 ProcessPoolExecutor 로 "리전 파일 + 청크 묶음" 단위 작업을 나눈다.
    맵블록마다 자체 name-id 매핑을 가지므로 프로세스끼리 노드 id 를 공유할 필요가 없다.
    sqlite 쓰기는 항상 메인 프로세스 한 곳에서만 한다.

엣지 케이스:
    * 1.2~1.17 청크와 1.18+ 청크가 섞인 세이브도 청크마다 형식을 판별해 모두 변환한다. (anvil.py)
      해석할 수 없는 형식의 청크는 건너뛰고 보고하며, 표본을 하나도 읽지 못하면 변환 전에 오류로 알린다.
      이 표본 점검은 사전 점검 없이 곧바로 변환해도 항상 실행된다. (ORD-029: 점검을 건너뛴 변환이 0블록 허공 월드를 만든 사고)
    * 변환한 노드가 하나도 없으면 월드 폴더를 지우고 이유와 대처법을 담은 ConversionError 로 끝낸다.
    * 손상된 청크는 건너뛰고(오류 목록에 기록) 계속 진행한다.
    * 취소하면 이번 실행이 만든 출력 폴더를 지운다.
"""

from __future__ import annotations

import time
from collections import Counter
from concurrent.futures import FIRST_COMPLETED, Future, ProcessPoolExecutor, wait
from dataclasses import dataclass, field, replace
from pathlib import Path
from typing import Callable, Optional, Protocol

import numpy as np

from .anvil import (
    FORMAT_MODERN, FORMAT_NUMERIC_LEGACY, LEGACY_FORMATS, MIN_SUPPORTED_DATA_VERSION,
    ChunkFormatError, ParsedChunk, RegionFile, RegionFormatError, UnsupportedVersionError,
    detect_chunk_format, list_region_files, parse_chunk,
)
from .blockmap import AIR_NODE, DEFAULT_BLOCK_MAP_PATH, BlockMap, MatchKind
from .legacy_blocks import UNKNOWN_BLOCK_PREFIX
from .level import LevelInfo, read_level_info
from .lighting import LIGHTING_COLUMN_COMPUTED, NodeLightTable, compute_column_param1
from .mapblock import (
    FLAG_DAY_NIGHT_DIFFERS, FLAG_GENERATED, FLAG_IS_UNDERGROUND, LIGHTING_INCOMPLETE, TIMESTAMP_UNKNOWN,
    MapBlockData, best_serialization_version, serialize_mapblock,
)
from .nbt import NbtError
from .playerdb import MOD_STORAGE_DB_NAME, PLAYERS_DB_NAME, StartFilesResult, write_start_databases
from .startpoint import StartPosition, find_start_position
from .worldwriter import LuantiWorldWriter, WorldMetadata, safe_folder_name

# Luanti 기본 mapgen_limit. 이 범위를 벗어난 노드는 월드에 만들 수 없다.
LUANTI_COORDINATE_LIMIT = 31007
CHUNKS_PER_BATCH = 32
MAX_RECORDED_ERRORS = 50

# 사전 계산에서 표본이 없을 때 쓰는 보수적 기본값
DEFAULT_BLOCKS_PER_CHUNK = 25
DEFAULT_BYTES_PER_BLOCK = 1800
SQLITE_OVERHEAD_BYTES_PER_BLOCK = 40
SQLITE_SECONDS_PER_BLOCK = 0.0002

# Y 오프셋 자동 선택 값 (DEC-054). 둘 다 마인크래프트 바닥을 VoxeLibre 오버월드 바닥 -62 에 맞춘다.
MODERN_Y_OFFSET = 2       # 1.18+ : -64 -> -62
LEGACY_Y_OFFSET = -62     # 1.18 미만: 0 -> -62
FORMAT_PEEK_CHUNKS = 8    # 형식 판별에 읽어 볼 청크 수


class ConversionError(RuntimeError):
    """변환을 시작할 수 없거나 계속할 수 없을 때 (사용자에게 그대로 보여줄 메시지)."""


class CancelToken(Protocol):
    def is_set(self) -> bool: ...


@dataclass(frozen=True)
class ConversionOptions:
    """변환 설정. 모두 기본값으로 동작한다."""

    y_offset: Optional[int] = None           # None = 자동 (세이브 버전에 따라 +2 또는 -62, resolve_options 참고)
    x_offset: int = 0
    z_offset: int = 0
    mapgen_name: str = "singlenode"
    write_air_blocks: bool = True            # 변환된 청크 열 안의 "공기뿐인 맵블록"도 기록할지
    serialization_version: Optional[int] = None  # None = 사용 가능한 최고 버전(29 또는 28)
    workers: int = 1
    world_name: str = ""
    creative_mode: bool = False
    block_map_path: Optional[Path] = None
    calculate_light: bool = True             # param1(조명)을 직접 계산할지. 끄면 어두운 월드가 된다(lighting.py 참고)

    def validate(self) -> None:
        if self.x_offset % 16 != 0 or self.z_offset % 16 != 0:
            raise ConversionError("x/z 오프셋은 맵블록 정렬을 위해 16의 배수여야 합니다.")
        if self.workers < 1:
            raise ConversionError("workers 는 1 이상이어야 합니다.")

    def resolved_block_map_path(self) -> Path:
        return self.block_map_path or DEFAULT_BLOCK_MAP_PATH


@dataclass
class ConversionStats:
    """변환 집계. 프로세스 간에 합치기 쉽도록 단순한 값만 담는다."""

    chunks_converted: int = 0
    chunks_empty: int = 0          # 공기뿐이거나 섹션이 없는 청크
    chunks_incomplete: int = 0     # 월드 생성이 끝나지 않은 청크 (Status != full)
    chunks_unsupported: int = 0    # 해석할 수 없는 형식
    chunks_failed: int = 0         # 손상 등으로 읽지 못한 청크
    chunks_out_of_range: int = 0   # Luanti 좌표 한계를 벗어난 청크
    chunks_unpopulated: int = 0    # 1.2~1.12 의 TerrainPopulated=0 청크 (장식 전이지만 변환 대상)
    blocks_written: int = 0
    bytes_written: int = 0
    nodes_converted: int = 0       # 변환한(공기 제외) 노드 수
    chunks_by_format: Counter = field(default_factory=Counter)  # 청크 형식(FORMAT_*) -> 해석한 청크 수
    kind_counts: Counter = field(default_factory=Counter)      # MatchKind -> 노드 수
    default_blocks: Counter = field(default_factory=Counter)   # 대응 없음 -> 흙으로 바꾼 MC 블록 이름 -> 노드 수
    rule_blocks: Counter = field(default_factory=Counter)      # 규칙(근사)으로 대응한 MC 블록 이름 -> 노드 수
    errors: list = field(default_factory=list)

    def merge(self, other: "ConversionStats") -> None:
        for name in (
            "chunks_converted", "chunks_empty", "chunks_incomplete", "chunks_unsupported", "chunks_failed",
            "chunks_out_of_range", "chunks_unpopulated", "blocks_written", "bytes_written", "nodes_converted",
        ):
            setattr(self, name, getattr(self, name) + getattr(other, name))
        self.chunks_by_format.update(other.chunks_by_format)
        self.kind_counts.update(other.kind_counts)
        self.default_blocks.update(other.default_blocks)
        self.rule_blocks.update(other.rule_blocks)
        room = MAX_RECORDED_ERRORS - len(self.errors)
        if room > 0:
            self.errors.extend(other.errors[:room])

    def record_error(self, message: str) -> None:
        if len(self.errors) < MAX_RECORDED_ERRORS:
            self.errors.append(message)

    @property
    def chunks_processed(self) -> int:
        return (self.chunks_converted + self.chunks_empty + self.chunks_incomplete
                + self.chunks_unsupported + self.chunks_failed + self.chunks_out_of_range)


# ---------------------------------------------------------------------------
# 청크 -> 맵블록
# ---------------------------------------------------------------------------

ConvertedBlock = tuple[int, int, int, bytes]  # (block_x, block_y, block_z, 직렬화된 바이트)

_ZERO_PARAM1 = np.zeros(4096, dtype=np.uint8)


class ChunkConverter:
    """파싱된 청크 하나를 Luanti 맵블록 목록으로 바꾼다. 인스턴스는 프로세스마다 하나씩 쓴다."""

    def __init__(self, block_map: BlockMap, options: ConversionOptions) -> None:
        if options.y_offset is None:
            raise ValueError("y_offset 이 정해지지 않았습니다. resolve_options() 로 자동 값을 먼저 채우세요.")
        self.block_map = block_map
        self.options = options
        self.serialization_version = options.serialization_version or best_serialization_version()
        # 노드 이름 <-> 이 변환기 내부 id. id 0 은 항상 공기여서 np.zeros 가 곧 "공기로 채움"이다.
        self._id_by_name: dict[str, int] = {AIR_NODE: 0}
        self._name_by_id: dict[int, str] = {0: AIR_NODE}
        self._light_table = NodeLightTable.load() if options.calculate_light else None

    def _node_id(self, node_name: str) -> int:
        existing = self._id_by_name.get(node_name)
        if existing is not None:
            return existing
        new_id = len(self._id_by_name)
        self._id_by_name[node_name] = new_id
        self._name_by_id[new_id] = node_name
        return new_id

    def _section_lookup(self, palette, indices: np.ndarray, stats: ConversionStats):
        """팔레트 항목마다 (노드 id, param2) 를 구해 룩업 배열 두 개로 돌려준다."""
        lut_id = np.zeros(len(palette), dtype=np.uint16)
        lut_param2 = np.zeros(len(palette), dtype=np.uint8)
        counts = None
        for position, entry in enumerate(palette):
            resolved, kind = self.block_map.resolve(entry.name, entry.properties)
            lut_id[position] = self._node_id(resolved.node_name)
            lut_param2[position] = resolved.param2 & 0xFF
            if kind in (MatchKind.DEFAULT, MatchKind.RULE):
                if counts is None:
                    counts = np.bincount(indices.ravel(), minlength=len(palette))
                amount = int(counts[position])
                if amount:
                    target = stats.default_blocks if kind == MatchKind.DEFAULT else stats.rule_blocks
                    target[entry.name] += amount
        return lut_id, lut_param2

    def convert(self, chunk: ParsedChunk, stats: ConversionStats) -> list[ConvertedBlock]:
        """청크를 변환한다. 쓸 블록이 없으면 빈 목록(stats 에 이유가 기록됨)."""
        options = self.options
        if not chunk.sections:
            stats.chunks_empty += 1
            return []

        lowest_section = min(section.section_y for section in chunk.sections)
        highest_section = max(section.section_y for section in chunk.sections)
        column_base_y = ((lowest_section * 16 + options.y_offset) // 16) * 16
        column_top_y = (highest_section + 1) * 16 + options.y_offset          # 배타적 상한
        block_count = -(-(column_top_y - column_base_y) // 16)

        # Luanti 좌표 한계 검사 (x: 청크 한 칸 폭, z: 뒤집힌 범위, y: 열 전체)
        min_x = chunk.chunk_x * 16 + options.x_offset
        max_z = -1 - chunk.chunk_z * 16 + options.z_offset
        min_z = max_z - 15
        if (abs(min_x) > LUANTI_COORDINATE_LIMIT or abs(min_x + 15) > LUANTI_COORDINATE_LIMIT
                or abs(min_z) > LUANTI_COORDINATE_LIMIT or abs(max_z) > LUANTI_COORDINATE_LIMIT
                or abs(column_base_y) > LUANTI_COORDINATE_LIMIT
                or abs(column_base_y + block_count * 16) > LUANTI_COORDINATE_LIMIT):
            stats.chunks_out_of_range += 1
            stats.record_error(f"청크 ({chunk.chunk_x},{chunk.chunk_z}) 가 Luanti 좌표 한계(±{LUANTI_COORDINATE_LIMIT})를 벗어나 건너뜁니다")
            return []

        rows = block_count * 16
        column_param0 = np.zeros((rows, 16, 16), dtype=np.uint16)   # [y][z][x]
        column_param2 = np.zeros((rows, 16, 16), dtype=np.uint8)
        any_node = False
        chunk_stats = ConversionStats()
        for section in chunk.sections:
            lut_id, lut_param2 = self._section_lookup(section.palette, section.indices, chunk_stats)
            section_param0 = lut_id[section.indices]
            if not section_param0.any():
                continue  # 공기뿐인 섹션: 열은 이미 0(공기)
            any_node = True
            start = section.section_y * 16 + options.y_offset - column_base_y
            # z 뒤집기: [y][z][x] 의 z 축만 반전
            column_param0[start:start + 16] = section_param0[:, ::-1, :]
            column_param2[start:start + 16] = lut_param2[section.indices][:, ::-1, :]
            chunk_stats.nodes_converted += int(np.count_nonzero(section_param0))

        if not any_node:
            stats.chunks_empty += 1
            return []

        stats.nodes_converted += chunk_stats.nodes_converted
        stats.default_blocks.update(chunk_stats.default_blocks)
        stats.rule_blocks.update(chunk_stats.rule_blocks)
        stats.chunks_converted += 1

        block_x = chunk.chunk_x + options.x_offset // 16
        block_z = -chunk.chunk_z - 1 + options.z_offset // 16
        first_block_y = column_base_y // 16

        # 블록별로 "공기 아님" 여부와, 위쪽에 막힌 블록이 있는지(= 지하 플래그)를 미리 계산
        block_param0 = [
            column_param0[index * 16:(index + 1) * 16].transpose(1, 0, 2).reshape(4096)  # [z][y][x] 순서
            for index in range(block_count)
        ]
        has_nodes = [bool(block.any()) for block in block_param0]
        covered_above = [any(has_nodes[index + 1:]) for index in range(block_count)]

        # 조명: 열 전체를 한 번에 계산해 맵블록별로 자른다. (끄면 param1 = 0, lighting_complete = 미완료)
        column_param1 = None
        if self._light_table is not None:
            column_param1 = compute_column_param1(column_param0, self._name_by_id, self._light_table)

        blocks: list[ConvertedBlock] = []
        for index in range(block_count):
            if not has_nodes[index] and not options.write_air_blocks:
                continue
            flags = FLAG_GENERATED | (FLAG_IS_UNDERGROUND if covered_above[index] else 0)
            param2 = column_param2[index * 16:(index + 1) * 16].transpose(1, 0, 2).reshape(4096)
            param1 = _ZERO_PARAM1
            lighting_complete = LIGHTING_INCOMPLETE
            if column_param1 is not None:
                param1 = column_param1[index * 16:(index + 1) * 16].transpose(1, 0, 2).reshape(4096)
                lighting_complete = LIGHTING_COLUMN_COMPUTED
                if np.any((param1 & 0x0F) != (param1 >> 4)):
                    flags |= FLAG_DAY_NIGHT_DIFFERS
            block = MapBlockData(
                param0=block_param0[index], param1=param1, param2=param2,
                name_by_id=self._name_by_id, flags=flags,
                lighting_complete=lighting_complete, timestamp=TIMESTAMP_UNKNOWN,
            )
            blob = serialize_mapblock(block, self.serialization_version)
            blocks.append((block_x, first_block_y + index, block_z, blob))
            stats.blocks_written += 1
            stats.bytes_written += len(blob)
        return blocks


# ---------------------------------------------------------------------------
# 작업 단위 (프로세스 풀에서 실행)
# ---------------------------------------------------------------------------

@dataclass
class BatchTask:
    region_path: str
    coordinates: list  # [(local_x, local_z), ...]


@dataclass
class BatchResult:
    blocks: list
    stats: ConversionStats
    chunk_count: int


class BatchRunner:
    """청크 묶음을 읽어 변환하는 실행기. 프로세스마다 하나를 만들어 BlockMap 로딩을 한 번만 한다."""

    def __init__(self, options: ConversionOptions) -> None:
        self.converter = ChunkConverter(BlockMap.load(options.resolved_block_map_path()), options)

    def run(self, task: BatchTask) -> BatchResult:
        stats = ConversionStats()
        blocks: list[ConvertedBlock] = []
        with RegionFile(Path(task.region_path)) as region:
            for local_x, local_z in task.coordinates:
                name = f"{Path(task.region_path).name}[{local_x},{local_z}]"
                try:
                    root = region.read_chunk_nbt(local_x, local_z)
                    if root is None:
                        stats.chunks_empty += 1
                        continue
                    parsed = parse_chunk(root)
                    if parsed is None:
                        stats.chunks_incomplete += 1
                        continue
                    stats.chunks_by_format[parsed.source_format] += 1
                    if parsed.unpopulated:
                        stats.chunks_unpopulated += 1
                    blocks.extend(self.converter.convert(parsed, stats))
                except UnsupportedVersionError:
                    stats.chunks_unsupported += 1
                except (RegionFormatError, ChunkFormatError, NbtError, OSError, ValueError, EOFError) as error:
                    # 압축 오류(zlib.error 는 Exception 하위), 손상된 NBT 등: 이 청크만 포기하고 계속한다.
                    stats.chunks_failed += 1
                    stats.record_error(f"{name}: {type(error).__name__}: {error}")
                except Exception as error:  # noqa: BLE001 - 한 청크의 예상 못 한 오류가 전체 변환을 막지 않게 한다
                    stats.chunks_failed += 1
                    stats.record_error(f"{name}: 예상하지 못한 오류 {type(error).__name__}: {error}")
        return BatchResult(blocks, stats, len(task.coordinates))


_worker_runner: Optional[BatchRunner] = None


def _init_worker(options: ConversionOptions) -> None:
    global _worker_runner
    _worker_runner = BatchRunner(options)


def _run_in_worker(task: BatchTask) -> BatchResult:
    assert _worker_runner is not None, "워커가 초기화되지 않았습니다"
    return _worker_runner.run(task)


# ---------------------------------------------------------------------------
# 사전 계산 (청크 수 / 예상 시간 / 예상 디스크)
# ---------------------------------------------------------------------------

@dataclass
class ScanResult:
    world_dir: Path
    level: LevelInfo
    region_files: list
    chunk_count: int = 0
    region_bytes: int = 0
    sampled_chunks: int = 0
    estimated_blocks: int = 0
    estimated_bytes: int = 0
    estimated_seconds: float = 0.0
    warnings: list = field(default_factory=list)
    tasks: list = field(default_factory=list)      # BatchTask 목록 (변환 때 재사용)
    peeked_formats: Counter = field(default_factory=Counter)   # 형식 판별용으로 읽어 본 청크의 형식 -> 개수
    auto_y_offset: int = MODERN_Y_OFFSET
    auto_y_offset_reason: str = ""

    @property
    def is_legacy_world(self) -> bool:
        return self.auto_y_offset == LEGACY_Y_OFFSET


def choose_y_offset(level: LevelInfo, chunk_formats: Counter) -> tuple[int, str]:
    """세이브 버전에 맞는 Y 오프셋과 그 이유(보고서/요약용 한 줄)를 고른다. (DEC-054)"""
    if level.data_version is not None:
        if int(level.data_version) >= MIN_SUPPORTED_DATA_VERSION:
            return MODERN_Y_OFFSET, f"level.dat DataVersion {level.data_version} = 1.18 이상 (바닥 y=-64 -> -62)"
        return LEGACY_Y_OFFSET, f"level.dat DataVersion {level.data_version} = 1.18 미만 (바닥 y=0 -> -62)"
    legacy_count = sum(chunk_formats[name] for name in LEGACY_FORMATS)
    if legacy_count and chunk_formats[FORMAT_MODERN] == 0:
        kinds = ", ".join(name for name in LEGACY_FORMATS if chunk_formats[name])
        return LEGACY_Y_OFFSET, f"level.dat 에 DataVersion 없음, 청크 형식 {kinds} = 1.18 미만 (바닥 y=0 -> -62)"
    return MODERN_Y_OFFSET, "1.18 이상 형식으로 판단 (바닥 y=-64 -> -62)"


def resolve_options(options: ConversionOptions, scan: ScanResult) -> ConversionOptions:
    """자동(None)으로 둔 설정을 점검 결과로 채운 사본을 돌려준다. 변환/표본 변환은 항상 이 사본을 쓴다."""
    if options.y_offset is not None:
        return options
    return replace(options, y_offset=scan.auto_y_offset)


def _peek_chunk_formats(all_chunks: list, count: int) -> Counter:
    """청크 몇 개의 NBT 만 읽어 형식을 센다. 읽을 수 없는 청크는 세지 않는다. (손상 처리는 표본 변환이 담당)"""
    formats: Counter = Counter()
    for region_path, (local_x, local_z) in _evenly_spaced(all_chunks, count):
        try:
            with RegionFile(Path(region_path)) as region:
                root = region.read_chunk_nbt(local_x, local_z)
        except Exception:  # noqa: BLE001 - 형식 판별은 참고용이므로 어떤 오류든 건너뛴다
            continue
        if root is not None:
            formats[detect_chunk_format(root)] += 1
    return formats


def _build_tasks(region_files: list) -> tuple[list, int]:
    """리전 헤더만 읽어 작업 목록과 전체 청크 수를 만든다. 빠르다(청크 본문을 읽지 않음)."""
    tasks: list[BatchTask] = []
    total = 0
    for path in region_files:
        with RegionFile(path) as region:
            coordinates = region.present_chunks()
        total += len(coordinates)
        for start in range(0, len(coordinates), CHUNKS_PER_BATCH):
            tasks.append(BatchTask(str(path), coordinates[start:start + CHUNKS_PER_BATCH]))
    return tasks, total


def _evenly_spaced(items: list, count: int) -> list:
    if len(items) <= count:
        return list(items)
    step = len(items) / count
    return [items[int(index * step)] for index in range(count)]


def scan_world(
    world_dir: Path,
    options: Optional[ConversionOptions] = None,
    sample_size: int = 12,
    cancel: Optional[CancelToken] = None,
) -> ScanResult:
    """세이브 폴더를 점검하고 변환량을 예측한다.

    예측 방법: 청크를 균등 간격으로 sample_size 개 골라 실제로 변환(저장은 안 함)해 보고,
    청크당 평균 시간/블록 수/바이트를 전체 청크 수에 곱한다. 지형이 고르지 않은 월드에서는 오차가 크다.
    """
    options = options or ConversionOptions()
    options.validate()
    world_dir = Path(world_dir)
    if not world_dir.is_dir():
        raise ConversionError(f"세이브 폴더가 없습니다: {world_dir}")

    region_files = list_region_files(world_dir)
    if not region_files:
        raise ConversionError(
            f"{world_dir} 안에 region/*.mca 파일이 없습니다. "
            "마인크래프트 자바판 세이브 폴더(level.dat 과 region 폴더가 있는 폴더)를 선택하세요. "
            "베드록판(LevelDB) 세이브는 지원하지 않습니다."
        )

    level = read_level_info(world_dir)
    result = ScanResult(world_dir=world_dir, level=level, region_files=region_files, warnings=list(level.warnings))
    result.tasks, result.chunk_count = _build_tasks(region_files)
    result.region_bytes = sum(path.stat().st_size for path in region_files)
    if result.chunk_count == 0:
        raise ConversionError("리전 파일에 청크가 하나도 없습니다.")

    all_chunks = [(task.region_path, coordinate) for task in result.tasks for coordinate in task.coordinates]
    result.peeked_formats = _peek_chunk_formats(all_chunks, FORMAT_PEEK_CHUNKS)
    result.auto_y_offset, result.auto_y_offset_reason = choose_y_offset(level, result.peeked_formats)
    if sample_size <= 0:
        return result  # 표본 변환 없이 청크 수만 필요한 경우

    # 표본 변환
    sample = _evenly_spaced(all_chunks, sample_size)
    runner = BatchRunner(resolve_options(options, result))
    sample_stats = ConversionStats()
    started = time.perf_counter()
    for region_path, coordinate in sample:
        if cancel is not None and cancel.is_set():
            break
        batch = runner.run(BatchTask(region_path, [coordinate]))
        sample_stats.merge(batch.stats)
    elapsed = time.perf_counter() - started
    result.sampled_chunks = len(sample)

    usable = sample_stats.chunks_converted
    _reject_unreadable_sample(sample_stats, len(sample))
    if sample and usable == 0:
        result.warnings.append("표본 청크에서 변환할 블록을 찾지 못했습니다. 예상치는 기본값으로 계산했습니다.")

    if usable:
        blocks_per_chunk = sample_stats.blocks_written / usable
        bytes_per_block = sample_stats.bytes_written / max(1, sample_stats.blocks_written)
        seconds_per_chunk = elapsed / max(1, len(sample))
    else:
        blocks_per_chunk, bytes_per_block, seconds_per_chunk = DEFAULT_BLOCKS_PER_CHUNK, DEFAULT_BYTES_PER_BLOCK, 0.02

    convertible_chunks = result.chunk_count * (usable / len(sample) if sample and usable else 1.0)
    result.estimated_blocks = int(convertible_chunks * blocks_per_chunk)
    result.estimated_bytes = int(result.estimated_blocks * (bytes_per_block + SQLITE_OVERHEAD_BYTES_PER_BLOCK))
    effective_workers = max(1, options.workers) * 0.8 if options.workers > 1 else 1.0  # 프로세스 오버헤드 가정
    result.estimated_seconds = (
        result.chunk_count * seconds_per_chunk / effective_workers
        + result.estimated_blocks * SQLITE_SECONDS_PER_BLOCK
    )
    return result


def _reject_unreadable_sample(sample_stats: ConversionStats, sample_count: int) -> None:
    """표본 청크를 하나도 읽지 못했으면(전부 미지원 형식이거나 손상) 변환 전에 오류로 알린다."""
    if sample_count == 0:
        return
    if sample_stats.chunks_unsupported == sample_count:
        raise ConversionError(
            "표본으로 읽은 청크가 모두 해석할 수 없는 형식입니다. 이 변환기는 자바판 1.2 이상(Anvil .mca) 세이브를 "
            "지원합니다. 최신 마인크래프트로 월드를 한 번 열어 저장한 뒤 다시 시도하세요."
        )
    if sample_stats.chunks_unsupported + sample_stats.chunks_failed == sample_count:
        first_error = sample_stats.errors[0] if sample_stats.errors else "(기록 없음)"
        raise ConversionError(
            f"표본 청크 {sample_count}개를 하나도 읽지 못했습니다 "
            f"(미지원 형식 {sample_stats.chunks_unsupported}, 손상 {sample_stats.chunks_failed}). "
            f"세이브가 손상되었거나 지원하지 않는 형식입니다. 첫 오류: {first_error}"
        )


def describe_empty_result(stats: ConversionStats) -> str:
    """변환한 노드가 0개일 때 사용자에게 보여줄 이유와 대처법 (여러 줄)."""
    lines = [
        "변환된 블록이 0개여서 월드를 만들지 않았습니다. (빈 허공 월드가 생기는 것을 막기 위해 출력 폴더를 지움)",
        f"청크 {stats.chunks_processed:,}개 중: 미지원 형식 {stats.chunks_unsupported:,} / 손상 {stats.chunks_failed:,}"
        f" / 미완성 {stats.chunks_incomplete:,} / 비어 있음 {stats.chunks_empty:,} / 좌표 초과 {stats.chunks_out_of_range:,}",
        "대처법:",
    ]
    if stats.chunks_unsupported:
        lines.append("  - 해석할 수 없는 형식의 청크입니다. 최신 마인크래프트로 월드를 한 번 열어 저장한 뒤 다시 변환하세요.")
    if stats.chunks_failed:
        first_error = stats.errors[0] if stats.errors else "(기록 없음)"
        lines.append(f"  - 손상되었거나 읽을 수 없는 청크가 있습니다. 첫 오류: {first_error}")
    if stats.chunks_incomplete:
        lines.append("  - 월드 생성이 끝나지 않은 청크뿐입니다. 마인크래프트에서 그 지역을 직접 돌아다닌 뒤 저장하세요.")
    if stats.chunks_out_of_range:
        lines.append("  - Luanti 좌표 한계(±31007) 밖의 청크입니다. X/Z 오프셋으로 변환 영역을 옮기세요.")
    if stats.chunks_empty and stats.chunks_empty == stats.chunks_processed:
        lines.append("  - 모든 청크가 공기뿐입니다. 올바른 세이브 폴더(region 폴더가 있는 곳)를 골랐는지 확인하세요.")
    if len(lines) == 3:
        lines.append("  - 변환 대상 청크가 없습니다. 세이브 폴더를 확인하세요.")
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# 변환 실행
# ---------------------------------------------------------------------------

@dataclass
class ProgressInfo:
    chunks_done: int
    chunks_total: int
    blocks_written: int
    message: str = ""

    @property
    def fraction(self) -> float:
        return self.chunks_done / self.chunks_total if self.chunks_total else 0.0


ProgressCallback = Callable[[ProgressInfo], None]


@dataclass
class ConversionReport:
    output_dir: Path
    stats: ConversionStats
    scan: ScanResult
    options: ConversionOptions
    cancelled: bool = False
    elapsed_seconds: float = 0.0
    luanti_spawn: Optional[tuple[int, int, int]] = None
    serialization_version: int = 0
    y_offset_auto: bool = False      # options.y_offset 을 자동으로 고른 경우 (이유는 scan.auto_y_offset_reason)
    start_position: Optional[StartPosition] = None   # 첫 접속 시작 위치 (ORD-030). 정하지 못하면 None
    start_files: Optional[StartFilesResult] = None   # 시작 위치를 기록한 DB 파일


def to_luanti_position(minecraft_x: int, minecraft_y: int, minecraft_z: int, options: ConversionOptions) -> tuple[int, int, int]:
    """마인크래프트 블록 좌표를 Luanti 노드 좌표로 바꾼다. (문서/로그/테스트에서 같은 식을 쓰기 위한 단일 구현)

    options 는 resolve_options() 를 거친 것이어야 한다. (변환 결과의 report.options)
    """
    if options.y_offset is None:
        raise ValueError("y_offset 이 자동(None)인 설정입니다. resolve_options() 결과나 report.options 를 넘기세요.")
    return (
        minecraft_x + options.x_offset,
        minecraft_y + options.y_offset,
        -1 - minecraft_z + options.z_offset,
    )


def _unique_world_dir(output_parent: Path, folder_name: str) -> Path:
    candidate = output_parent / folder_name
    suffix = 2
    while candidate.exists():
        candidate = output_parent / f"{folder_name}_{suffix}"
        suffix += 1
    return candidate


def convert_world(
    world_dir: Path,
    output_parent: Path,
    options: Optional[ConversionOptions] = None,
    progress: Optional[ProgressCallback] = None,
    cancel: Optional[CancelToken] = None,
    scan: Optional[ScanResult] = None,
) -> ConversionReport:
    """마인크래프트 세이브를 output_parent 아래 새 Luanti 월드 폴더로 변환한다.

    표본 점검을 거치지 않은 scan(없거나 sample_size=0)이면 여기서 다시 점검한다. 출력 폴더를 만들기 전에
    "읽을 수 있는 청크가 없는 세이브"를 거부하기 위해서다. 변환 결과 노드가 0개이면 폴더를 지우고 ConversionError.
    """
    options = options or ConversionOptions()
    options.validate()
    started = time.perf_counter()
    if scan is None or scan.sampled_chunks == 0:
        scan = scan_world(world_dir, options, cancel=cancel)
    y_offset_auto = options.y_offset is None
    options = resolve_options(options, scan)
    output_parent = Path(output_parent)
    output_parent.mkdir(parents=True, exist_ok=True)

    world_name = options.world_name.strip() or scan.level.level_name or Path(world_dir).name
    output_dir = _unique_world_dir(output_parent, safe_folder_name(world_name))
    metadata = WorldMetadata(
        world_name=world_name,
        seed=scan.level.seed or 0,
        mapgen_name=options.mapgen_name,
        creative_mode=options.creative_mode,
    )
    stats = ConversionStats()
    report = ConversionReport(
        output_dir=output_dir, stats=stats, scan=scan, options=options,
        serialization_version=options.serialization_version or best_serialization_version(),
        y_offset_auto=y_offset_auto,
    )
    if scan.level.spawn is not None:
        report.luanti_spawn = to_luanti_position(*scan.level.spawn, options)

    writer = LuantiWorldWriter(output_dir, metadata)
    writer.open()
    try:
        cancelled = _run_tasks(scan, options, writer, stats, progress, cancel)
        report.elapsed_seconds = time.perf_counter() - started
        if cancelled:
            report.cancelled = True
            writer.discard()
        elif stats.nodes_converted == 0:
            writer.discard()
            raise ConversionError(describe_empty_result(stats))
        else:
            writer.flush()   # 시작 위치를 찾으려면 방금 쓴 맵블록을 DB 에서 읽을 수 있어야 한다
            _record_start_position(report, writer)
            writer.write_text_file("CONVERSION_REPORT.txt", render_report_text(report))
            writer.close()
    except BaseException:
        writer.discard()
        raise
    return report


def _record_start_position(report: ConversionReport, writer: LuantiWorldWriter) -> None:
    """변환된 지면 위에 시작 위치를 정해 players.sqlite / mod_storage.sqlite 에 기록한다. (ORD-030)

    Luanti 는 새 플레이어를 원점 부근에 놓는데 변환 월드의 그곳은 허공이라 첫 접속에 추락한다.
    스폰 기둥을 못 쓰면 변환 영역 중심으로 대신하므로(startpoint.py), 블록이 있는 한 위치는 항상 정해진다.
    """
    spawn_column = None if report.luanti_spawn is None else (report.luanti_spawn[0], report.luanti_spawn[2])
    start = find_start_position(writer.map_database_path, spawn_column)
    if start is None:
        return
    report.start_position = start
    report.start_files = write_start_databases(writer.world_dir, start)


def _emit(progress: Optional[ProgressCallback], stats: ConversionStats, total: int, message: str = "") -> None:
    if progress is not None:
        progress(ProgressInfo(stats.chunks_processed, total, stats.blocks_written, message))


def _run_tasks(
    scan: ScanResult,
    options: ConversionOptions,
    writer: LuantiWorldWriter,
    stats: ConversionStats,
    progress: Optional[ProgressCallback],
    cancel: Optional[CancelToken],
) -> bool:
    """작업을 실행한다. 취소되면 True."""

    def absorb(result: BatchResult) -> None:
        for block_x, block_y, block_z, blob in result.blocks:
            writer.write_block(block_x, block_y, block_z, blob)
        stats.merge(result.stats)
        _emit(progress, stats, scan.chunk_count, "변환 중")

    _emit(progress, stats, scan.chunk_count, "시작")
    if options.workers <= 1:
        runner = BatchRunner(options)
        for task in scan.tasks:
            if cancel is not None and cancel.is_set():
                return True
            absorb(runner.run(task))
        return False

    in_flight: set[Future] = set()
    max_in_flight = options.workers * 2  # 쓰기보다 변환이 앞서 나가며 메모리를 쌓는 것을 막는다
    pending_tasks = iter(scan.tasks)
    with ProcessPoolExecutor(max_workers=options.workers, initializer=_init_worker, initargs=(options,)) as executor:
        exhausted = False
        while in_flight or not exhausted:
            while not exhausted and len(in_flight) < max_in_flight:
                if cancel is not None and cancel.is_set():
                    exhausted = True
                    break
                task = next(pending_tasks, None)
                if task is None:
                    exhausted = True
                    break
                in_flight.add(executor.submit(_run_in_worker, task))
            if not in_flight:
                break
            done, in_flight = wait(in_flight, timeout=0.2, return_when=FIRST_COMPLETED)
            for future in done:
                absorb(future.result())
            if cancel is not None and cancel.is_set():
                for future in in_flight:
                    future.cancel()
                executor.shutdown(wait=True, cancel_futures=True)
                return True
    return False


# ---------------------------------------------------------------------------
# 보고서
# ---------------------------------------------------------------------------

def describe_start_position_line(start: StartPosition) -> str:
    """보고서/GUI/CLI 가 같이 쓰는 한 줄."""
    return f"시작 위치: ({start.x}, {start.y}, {start.z}) (첫 접속 시 자동으로 여기서 시작)"


def describe_start_position(report: ConversionReport) -> list[str]:
    """보고서의 [시작 위치] 절 (이미 있어서 건드리지 않은 DB 가 있으면 그것도 알린다)."""
    start = report.start_position
    if start is None:
        return ["", "[시작 위치]", "  시작 위치를 정하지 못했습니다. (지면이 있는 블록 없음) 게임에서 /teleport 로 이동하세요."]
    lines = ["", "[시작 위치]", "  " + describe_start_position_line(start),
             f"  선택 이유: {start.description} (발 아래 노드 {start.surface_node})",
             f"  기록: {PLAYERS_DB_NAME} 의 플레이어 singleplayer 위치, "
             f"{MOD_STORAGE_DB_NAME} 의 VoxeLibre 월드 스폰(사망 후 리스폰도 이 위치)"]
    if report.start_files is not None and report.start_files.skipped:
        lines.append(f"  이미 있어서 건드리지 않은 파일: {', '.join(report.start_files.skipped)}")
    return lines


def render_report_text(report: ConversionReport) -> str:
    """변환 결과를 사람이 읽는 한국어 텍스트로 만든다. (월드 폴더의 CONVERSION_REPORT.txt)"""
    stats, options = report.stats, report.options
    lines = [
        "마인크래프트 -> Luanti 변환 보고서",
        "=" * 40,
        f"원본: {report.scan.world_dir}",
        f"출력: {report.output_dir}",
        f"원본 월드 이름: {report.scan.level.level_name or '(알 수 없음)'}  / 버전: {report.scan.level.version_name or '(알 수 없음)'}",
        f"맵블록 직렬화 버전: {report.serialization_version} ({'zstd' if report.serialization_version == 29 else 'zlib'})",
        f"소요 시간: {report.elapsed_seconds:.1f}초",
        "",
        "[좌표 변환]",
        f"  Luanti x = MC x {options.x_offset:+d}",
        f"  Luanti y = MC y {options.y_offset:+d}   "
        + (f"(자동 선택: {report.scan.auto_y_offset_reason})" if report.y_offset_auto else "(직접 지정)"),
        f"  Luanti z = -1 - MC z {options.z_offset:+d}   (z 뒤집힘: MC 북쪽(-z) = Luanti +Z)",
    ]
    if report.luanti_spawn is not None:
        x, y, z = report.luanti_spawn
        lines.append(f"  원래 스폰 위치 -> Luanti 좌표 ({x}, {y}, {z})  게임에서: /teleport {x} {y + 1} {z}")
    lines += describe_start_position(report)
    format_text = " / ".join(f"{name} {count:,}" for name, count in sorted(stats.chunks_by_format.items()))
    lines += [
        "",
        "[청크]",
        f"  변환됨 {stats.chunks_converted} / 비어 있음 {stats.chunks_empty} / 미완성 {stats.chunks_incomplete}"
        f" / 미지원 형식 {stats.chunks_unsupported} / 손상 {stats.chunks_failed} / 좌표 초과 {stats.chunks_out_of_range}",
        f"  청크 형식: {format_text or '(해석한 청크 없음)'}",
    ]
    if stats.chunks_unpopulated:
        lines.append(f"  장식 전(TerrainPopulated=0) 청크 {stats.chunks_unpopulated:,}개도 지형 그대로 변환함 (나무/광석이 없을 수 있음)")
    lines += [
        f"  쓴 맵블록 {stats.blocks_written}개, {stats.bytes_written / 1024 / 1024:.1f} MiB(압축 후, DB 오버헤드 제외)",
        f"  변환한 노드(공기 제외) {stats.nodes_converted:,}개",
    ]
    unknown_ids = Counter({name: count for name, count in stats.default_blocks.items()
                           if name.startswith(UNKNOWN_BLOCK_PREFIX)})
    other_defaults = stats.default_blocks - unknown_ids
    lines += ["", "[대응 없는 블록 -> 흙(mcl_core:dirt)으로 대체]"]
    lines += [f"  {name}: {count:,}칸" for name, count in other_defaults.most_common()] or ["  (없음)"]
    if unknown_ids:
        lines += ["", "[숫자 ID 표에 없는 블록 (포지 모드 블록 등) -> 흙(mcl_core:dirt)으로 대체]"]
        lines += [f"  ID {name.removeprefix(UNKNOWN_BLOCK_PREFIX)}: {count:,}칸" for name, count in unknown_ids.most_common()]
    lines += ["", "[규칙으로 근사 대응한 블록 (정확하지 않을 수 있음; 공기로 바뀐 것 포함)]"]
    lines += [f"  {name}: {count:,}칸" for name, count in stats.rule_blocks.most_common()] or ["  (없음)"]
    if stats.errors:
        lines += ["", "[오류가 난 청크 (최대 %d건 기록)]" % MAX_RECORDED_ERRORS]
        lines += [f"  {message}" for message in stats.errors]
    lines += [
        "",
        "[알려진 한계]",
        "  엔티티, 블록 엔티티(상자 내용/간판 글자/스포너 설정), 바이옴 색, 계단 모서리 모양, 문 열림, 연결형 블록은 변환하지 않습니다.",
        "  조명은 변환기가 새로 계산한 근사값입니다. (마인크래프트의 원래 조명이 아님. 청크 경계는 Luanti 가 로드 시 보정)"
        if report.options.calculate_light else
        "  조명 계산을 껐으므로 월드가 어둡게 보입니다. (게임 안에서 /fixlight 로 일부 영역을 고칠 수 있음)",
        "  네더/엔드 차원은 변환하지 않습니다. (오버월드 region 폴더만 처리)",
    ]
    if stats.chunks_by_format[FORMAT_NUMERIC_LEGACY]:
        lines.append("  1.13 이전 세이브: 블록 엔티티에 있던 정보(침대 색, 화분 내용, 머리 종류, 깃발 무늬)는 기본값이 됩니다.")
    lines.append("")
    return "\n".join(lines)
