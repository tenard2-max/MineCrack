"""level.dat(gzip NBT)에서 변환에 필요한 정보만 뽑는다.

level.dat 이 없거나 읽을 수 없어도 변환 자체는 가능하므로, 이 모듈은 예외 대신 경고 문자열을 돌려준다.
(리전 파일만 있는 폴더를 시험용으로 변환할 수 있게 하기 위함)
"""

from __future__ import annotations

from dataclasses import dataclass, field
from pathlib import Path
from typing import Optional

from .nbt import NbtError, parse_compressed_nbt


@dataclass
class LevelInfo:
    level_name: str = ""
    seed: Optional[int] = None
    version_name: str = ""
    data_version: Optional[int] = None
    spawn: Optional[tuple[int, int, int]] = None      # 마인크래프트 좌표 (x, y, z)
    warnings: list[str] = field(default_factory=list)


def read_level_info(world_dir: Path) -> LevelInfo:
    """세이브 폴더의 level.dat 을 읽는다. 실패하면 경고만 담은 LevelInfo 를 반환한다."""
    info = LevelInfo()
    level_path = Path(world_dir) / "level.dat"
    if not level_path.is_file():
        info.warnings.append("level.dat 가 없습니다. 월드 이름/시드/스폰 정보 없이 변환합니다.")
        return info
    try:
        _, root = parse_compressed_nbt(level_path.read_bytes())
    except (NbtError, OSError, EOFError, ValueError) as error:
        info.warnings.append(f"level.dat 를 읽지 못했습니다: {error}")
        return info

    data = root.get("Data", {})
    info.level_name = str(data.get("LevelName", ""))
    info.data_version = data.get("DataVersion")
    version = data.get("Version", {})
    if isinstance(version, dict):
        info.version_name = str(version.get("Name", ""))

    # 시드: 1.16+ 는 WorldGenSettings.seed, 그 이전은 RandomSeed
    seed = data.get("WorldGenSettings", {}).get("seed") if isinstance(data.get("WorldGenSettings"), dict) else None
    if seed is None:
        seed = data.get("RandomSeed")
    info.seed = int(seed) if seed is not None else None

    if all(key in data for key in ("SpawnX", "SpawnY", "SpawnZ")):
        info.spawn = (int(data["SpawnX"]), int(data["SpawnY"]), int(data["SpawnZ"]))
    return info
