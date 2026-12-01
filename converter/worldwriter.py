"""Luanti 월드 폴더 쓰기: world.mt, map_meta.txt, map.sqlite.

map.sqlite 스키마는 Luanti 5.12+ 가 직접 만드는 것과 동일하게 맞췄다. (5.18 에서 새 월드를 만들어 확인)
    CREATE TABLE `blocks` (`x` INTEGER,`y` INTEGER,`z` INTEGER,`data` BLOB NOT NULL,
                           PRIMARY KEY (`x`, `z`, `y`))
5.12 이전 버전은 (z<<24)+(y<<12)+x 정수 pos 키를 쓰는 옛 스키마였으므로 이 변환기의 출력은 5.12+ 전용이다. (DEC-042)

성능/안전 메모:
  * 대량 삽입 속도를 위해 journal_mode=OFF, synchronous=OFF 로 쓰고, 일정 개수마다 커밋한다.
    변환 도중 전원이 꺼지면 DB 가 손상될 수 있지만, 변환기는 항상 "새 폴더"에 쓰므로
    실패하면 폴더를 지우고 다시 변환하면 된다. 완료 시에는 정상 모드로 닫는다.
  * 출력 월드 폴더가 이미 있고 비어 있지 않으면 거부한다. (기존 월드를 덮어쓰지 않음)
"""

from __future__ import annotations

import re
import shutil
import sqlite3
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

GAME_ID = "VoxeLibre"
BLOCKS_PER_COMMIT = 2000

# 월드 폴더 이름으로 쓸 수 없는 문자 (Windows 기준)
_INVALID_FOLDER_CHARS = re.compile(r'[<>:"/\\|?*\x00-\x1f]')

_CREATE_BLOCKS_TABLE = (
    "CREATE TABLE IF NOT EXISTS `blocks` ("
    "`x` INTEGER,`y` INTEGER,`z` INTEGER,`data` BLOB NOT NULL,"
    "PRIMARY KEY (`x`, `z`, `y`))"
)


class WorldOutputError(RuntimeError):
    """출력 폴더를 쓸 수 없을 때."""


def safe_folder_name(world_name: str) -> str:
    """월드 이름을 폴더 이름으로 쓸 수 있게 정리한다. 비면 'converted_world'."""
    cleaned = _INVALID_FOLDER_CHARS.sub("_", world_name).strip(" .")
    return cleaned or "converted_world"


@dataclass(frozen=True)
class WorldMetadata:
    """world.mt / map_meta.txt 에 기록할 값."""

    world_name: str
    seed: int = 0
    mapgen_name: str = "singlenode"
    creative_mode: bool = False
    enable_damage: bool = True


def render_world_mt(metadata: WorldMetadata) -> str:
    """world.mt 내용. 키 목록은 doc/world_format.md 의 world.mt 절을 따른다."""
    return (
        f"gameid = {GAME_ID}\n"
        f"world_name = {metadata.world_name}\n"
        f"creative_mode = {str(metadata.creative_mode).lower()}\n"
        f"enable_damage = {str(metadata.enable_damage).lower()}\n"
        "backend = sqlite3\n"
        "player_backend = sqlite3\n"
        "auth_backend = sqlite3\n"
        "mod_storage_backend = sqlite3\n"
    )


def render_map_meta(metadata: WorldMetadata) -> str:
    """map_meta.txt 내용. 나머지 맵젠 값은 Luanti 가 처음 실행할 때 기본값으로 채운다."""
    return (
        f"mg_name = {metadata.mapgen_name}\n"
        f"seed = {metadata.seed & 0xFFFFFFFFFFFFFFFF}\n"
        "[end_of_params]\n"
    )


class LuantiWorldWriter:
    """새 Luanti 월드 폴더를 만들고 맵블록을 쌓는다. with 문으로 사용한다."""

    def __init__(self, world_dir: Path, metadata: WorldMetadata) -> None:
        self.world_dir = Path(world_dir)
        self.metadata = metadata
        self.blocks_written = 0
        self.created_by_us = False
        self._connection: Optional[sqlite3.Connection] = None
        self._pending: list[tuple[int, int, int, bytes]] = []

    @property
    def map_database_path(self) -> Path:
        return self.world_dir / "map.sqlite"

    # --- 수명 주기 ----------------------------------------------------------

    def __enter__(self) -> "LuantiWorldWriter":
        self.open()
        return self

    def __exit__(self, exc_type, exc, traceback) -> None:
        self.close()

    def open(self) -> None:
        if self.world_dir.exists() and any(self.world_dir.iterdir()):
            raise WorldOutputError(
                f"출력 폴더가 이미 있고 비어 있지 않습니다: {self.world_dir}\n"
                "기존 월드를 덮어쓰지 않기 위해 새 이름을 사용해 주세요."
            )
        self.world_dir.mkdir(parents=True, exist_ok=True)
        self.created_by_us = True
        (self.world_dir / "world.mt").write_text(render_world_mt(self.metadata), encoding="utf-8", newline="\n")
        (self.world_dir / "map_meta.txt").write_text(render_map_meta(self.metadata), encoding="utf-8", newline="\n")

        self._connection = sqlite3.connect(self.world_dir / "map.sqlite")
        # 대량 삽입 동안만 안전성을 낮춘다. close() 에서 정상 모드로 돌려놓는다.
        self._connection.execute("PRAGMA journal_mode=OFF")
        self._connection.execute("PRAGMA synchronous=OFF")
        self._connection.execute(_CREATE_BLOCKS_TABLE)
        self._connection.commit()

    def close(self) -> None:
        if self._connection is None:
            return
        self.flush()
        self._connection.commit()
        self._connection.execute("PRAGMA synchronous=NORMAL")
        self._connection.close()
        self._connection = None

    def discard(self) -> None:
        """취소/실패 시 이 실행이 만든 월드 폴더를 지운다. (이전에 있던 폴더는 건드리지 않음)"""
        self.close()
        if self.created_by_us and self.world_dir.exists():
            shutil.rmtree(self.world_dir, ignore_errors=True)

    # --- 쓰기 ---------------------------------------------------------------

    def write_block(self, block_x: int, block_y: int, block_z: int, blob: bytes) -> None:
        """맵블록 좌표(블록 단위)와 직렬화된 데이터를 저장한다. 같은 좌표는 덮어쓴다."""
        if self._connection is None:
            raise WorldOutputError("월드가 열려 있지 않습니다")
        self._pending.append((block_x, block_y, block_z, blob))
        self.blocks_written += 1
        if len(self._pending) >= BLOCKS_PER_COMMIT:
            self.flush()

    def flush(self) -> None:
        if self._connection is None or not self._pending:
            return
        self._connection.executemany(
            "INSERT OR REPLACE INTO blocks (x, y, z, data) VALUES (?, ?, ?, ?)", self._pending
        )
        self._connection.commit()
        self._pending.clear()

    def write_text_file(self, file_name: str, content: str) -> None:
        """월드 폴더에 보조 텍스트 파일(변환 보고서 등)을 쓴다."""
        (self.world_dir / file_name).write_text(content, encoding="utf-8", newline="\n")
