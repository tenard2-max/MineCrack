"""헤드리스 Luanti 서버로 변환 결과 월드를 열어 검증하는 개발용 도구.

기존 tools/run_selftest.ps1 와 같은 방식(luanti --server + VoxeLibre 게임 경로)으로 동작하되,
Python 에서 호출할 수 있게 만들었다.

안전 원칙:
  * 사용자의 월드 폴더를 직접 열지 않는다. 항상 임시 폴더로 *복사*한 뒤 그 복사본에서 서버를 띄운다.
    (서버가 map.sqlite 를 갱신하고, 검증 모드가 worldmods 에 들어가기 때문)
  * third_party 는 읽기만 한다. (게임 경로로 지정할 뿐 수정하지 않는다.)

사용 예:
  python -m converter.verify.headless_verify dump-nodes
      -> converter/data/voxelibre_nodes.tsv 갱신 (블록 대응표 기준 자료)
  python -m converter.verify.headless_verify check-world <월드폴더> <기대값.json>
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from dataclasses import dataclass, field
from pathlib import Path
from typing import Optional

from converter.luanti_paths import find_luanti_exe as find_luanti_exe_or_none

PROJECT_ROOT = Path(__file__).resolve().parents[2]
VERIFY_MOD_SOURCE = Path(__file__).resolve().parent / "lua_mods" / "mc_convert_verify"
NODE_DUMP_PATH = PROJECT_ROOT / "converter" / "data" / "voxelibre_nodes.tsv"
LOG_TAG = "[CONVERT_VERIFY]"


class LuantiNotFoundError(RuntimeError):
    """luanti.exe 또는 VoxeLibre 게임 폴더를 찾지 못했을 때."""


@dataclass
class HeadlessResult:
    """헤드리스 실행 결과."""

    finished: bool = False          # [CONVERT_VERIFY] DONE 줄을 봤는가
    ok_count: int = 0
    fail_count: int = 0
    verify_lines: list[str] = field(default_factory=list)   # [CONVERT_VERIFY] 줄
    error_lines: list[str] = field(default_factory=list)    # ERROR[...] 줄
    warning_lines: list[str] = field(default_factory=list)  # WARNING[...] 줄
    world_copy: Optional[Path] = None                        # 임시 월드 복사본 경로 (보존한 경우)

    @property
    def succeeded(self) -> bool:
        return self.finished and self.fail_count == 0 and not self.error_lines


def find_luanti_exe() -> Path:
    """luanti.exe 를 찾는다. (탐색 규칙은 converter.luanti_paths 와 공유, 못 찾으면 예외)"""
    found = find_luanti_exe_or_none()
    if found is None:
        raise LuantiNotFoundError("luanti.exe 를 찾지 못했습니다. 환경변수 LUANTI_EXE 로 경로를 지정하세요.")
    return found


def find_game_root() -> Path:
    """VoxeLibre 가 들어 있는 게임 루트(third_party)를 반환한다. (읽기 전용 사용)"""
    game_root = PROJECT_ROOT / "third_party"
    if not (game_root / "VoxeLibre" / "game.conf").is_file():
        raise LuantiNotFoundError("third_party/VoxeLibre 가 없습니다. README 의 개발 환경 절을 참고하세요.")
    return game_root


def run_headless(
    world_source: Optional[Path] = None,
    expect: Optional[dict] = None,
    timeout_seconds: int = 240,
    keep_world_copy: bool = False,
    port: int = 30198,
) -> HeadlessResult:
    """임시 월드 복사본에서 헤드리스 서버를 실행하고 결과를 해석한다.

    world_source 가 None 이면 빈 VoxeLibre 월드로 실행한다(노드 덤프 전용).
    expect 가 있으면 verify_expect.json 으로 기록해 검증 모드를 켠다.
    """
    luanti_exe = find_luanti_exe()
    game_root = find_game_root()

    temp_root = Path(tempfile.mkdtemp(prefix="mc_convert_verify_"))
    world_dir = temp_root / "world"
    try:
        if world_source is not None:
            shutil.copytree(world_source, world_dir)
        else:
            world_dir.mkdir()
        # world.mt 가 없으면 만든다. (변환기가 만든 월드는 이미 있다.)
        world_mt = world_dir / "world.mt"
        if not world_mt.exists():
            world_mt.write_text(
                "gameid = VoxeLibre\nworld_name = verify\nbackend = sqlite3\n"
                "player_backend = sqlite3\nauth_backend = sqlite3\nmod_storage_backend = sqlite3\n",
                encoding="ascii",
            )
        shutil.copytree(VERIFY_MOD_SOURCE, world_dir / "worldmods" / "mc_convert_verify")
        if expect is not None:
            (world_dir / "verify_expect.json").write_text(json.dumps(expect), encoding="utf-8")

        config_path = temp_root / "verify.conf"
        config_path.write_text(
            f"port = {port}\nserver_announce = false\nmax_forceloaded_blocks = 200\n", encoding="ascii"
        )
        log_path = temp_root / "debug.txt"
        stdout_path = temp_root / "stdout.log"

        environment = dict(os.environ)
        environment["MINETEST_GAME_PATH"] = str(game_root)
        environment["LUANTI_GAME_PATH"] = str(game_root)
        command = [
            str(luanti_exe), "--server", "--world", str(world_dir), "--gameid", "VoxeLibre",
            "--config", str(config_path), "--logfile", str(log_path),
        ]
        with open(stdout_path, "wb") as stdout_file:
            try:
                subprocess.run(
                    command, env=environment, stdout=stdout_file, stderr=subprocess.STDOUT,
                    timeout=timeout_seconds, check=False,
                )
            except subprocess.TimeoutExpired:
                # 제한 시간 초과: subprocess.run 이 자식 프로세스를 이미 종료한다. finished=False 로 보고된다.
                pass

        result = _parse_logs([log_path, stdout_path])
        # 검증 모드가 만든 노드 목록은 임시 폴더에 있으므로 호출자가 쓸 수 있게 보존 경로를 알려 준다.
        if keep_world_copy:
            result.world_copy = world_dir
        return result
    finally:
        if not keep_world_copy:
            shutil.rmtree(temp_root, ignore_errors=True)


@dataclass
class EngineDatabaseReadback:
    """엔진 자신이 우리가 쓴 players.sqlite / mod_storage.sqlite 를 읽고 다시 쓴 결과. (ORD-030)"""

    player_fields: dict[str, str] = field(default_factory=dict)       # 엔진이 읽은 플레이어: name/position/hp/breath/yaw/pitch ...
    mod_storage: dict[str, dict[str, str]] = field(default_factory=dict)   # {모드 이름: {키: 값}}
    engine_players_schema: dict[str, str] = field(default_factory=dict)    # 엔진이 새로 만든 players.sqlite 의 {테이블: CREATE 문}
    log_lines: list[str] = field(default_factory=list)


def _run_engine_migration(world_dir: Path, option: str, backend: str, config_path: Path, log_path: Path,
                          timeout_seconds: int) -> list[str]:
    """`luanti --server --world <월드> --migrate-xxx <backend>` 를 실행하고 로그 줄을 돌려준다. 실패하면 예외."""
    environment = dict(os.environ)
    game_root = find_game_root()
    environment["MINETEST_GAME_PATH"] = str(game_root)
    environment["LUANTI_GAME_PATH"] = str(game_root)
    command = [str(find_luanti_exe()), "--server", "--world", str(world_dir), "--gameid", "VoxeLibre",
               option, backend, "--config", str(config_path), "--logfile", str(log_path)]
    completed = subprocess.run(command, env=environment, capture_output=True, text=True, errors="replace",
                               timeout=timeout_seconds, check=False)
    lines = (completed.stdout + completed.stderr).splitlines()
    if completed.returncode != 0 or not any("Successfully migrated" in line for line in lines):
        raise RuntimeError(f"{option} {backend} 가 실패했습니다 (코드 {completed.returncode}):\n" + "\n".join(lines[-20:]))
    return lines


def read_databases_via_engine(world_source: Path, timeout_seconds: int = 120) -> EngineDatabaseReadback:
    """Luanti 엔진의 마이그레이션 기능으로 players.sqlite / mod_storage.sqlite 를 읽어 본다.

    클라이언트로 접속하지 않고도 "엔진이 이 DB 를 거부하지 않고 읽는지, 위치/체력/월드 스폰이 어떻게 해석되는지"를
    확인할 수 있다. 안전 원칙은 run_headless 와 같다: 월드 폴더를 직접 열지 않고 작은 파일만 임시 폴더로 복사한다.
    (맵 DB 는 복사하지 않는다 - 마이그레이션은 맵을 열지 않는다.)
    """
    temp_root = Path(tempfile.mkdtemp(prefix="mc_convert_dbread_"))
    try:
        world_dir = temp_root / "world"
        world_dir.mkdir()
        for file_name in ("world.mt", "map_meta.txt", "players.sqlite", "mod_storage.sqlite", "auth.sqlite"):
            if (Path(world_source) / file_name).is_file():
                shutil.copyfile(Path(world_source) / file_name, world_dir / file_name)
        config_path = temp_root / "verify.conf"
        config_path.write_text("port = 30198\nserver_announce = false\n", encoding="ascii")
        log_path = temp_root / "debug.txt"

        readback = EngineDatabaseReadback()
        # 1) 엔진이 읽어서 사람이 읽을 수 있는 files 백엔드로 옮기게 한다
        readback.log_lines += _run_engine_migration(world_dir, "--migrate-players", "files", config_path, log_path,
                                                    timeout_seconds)
        readback.log_lines += _run_engine_migration(world_dir, "--migrate-mod-storage", "files", config_path,
                                                    log_path, timeout_seconds)
        player_files = sorted((world_dir / "players").glob("*"))
        if player_files:
            for line in player_files[0].read_text(encoding="utf-8", errors="replace").splitlines():
                if line == "PlayerArgsEnd":
                    break
                key, separator, value = line.partition(" = ")
                if separator and key != "extended_attributes":
                    readback.player_fields[key] = value
        for storage_file in sorted((world_dir / "mod_storage").glob("*")):
            readback.mod_storage[storage_file.name] = json.loads(storage_file.read_text(encoding="utf-8"))

        # 2) 엔진이 players.sqlite 를 처음부터 새로 만들게 해서 엔진 스키마를 얻는다
        (world_dir / "players.sqlite").unlink(missing_ok=True)
        readback.log_lines += _run_engine_migration(world_dir, "--migrate-players", "sqlite3", config_path, log_path,
                                                    timeout_seconds)
        connection = sqlite3.connect(world_dir / "players.sqlite")
        try:
            readback.engine_players_schema = dict(
                connection.execute("SELECT name, sql FROM sqlite_master WHERE type = 'table'").fetchall())
        finally:
            connection.close()
        return readback
    finally:
        shutil.rmtree(temp_root, ignore_errors=True)


def _parse_logs(log_paths: list[Path]) -> HeadlessResult:
    """debug.txt / stdout 에서 검증 줄과 ERROR/WARNING 줄을 모은다."""
    result = HeadlessResult()
    seen: set[str] = set()
    for path in log_paths:
        if not path.exists():
            continue
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            if line in seen:
                continue
            seen.add(line)
            if LOG_TAG in line:
                result.verify_lines.append(line)
                if "DONE" in line:
                    result.finished = True
                    # "DONE ok=3 fail=0" 형태면 숫자를 읽는다. (덤프만 수행한 경우는 숫자 없음)
                    for token in line.split():
                        if token.startswith("ok="):
                            result.ok_count = int(token[3:])
                        elif token.startswith("fail="):
                            result.fail_count = int(token[5:])
                elif "FAIL" in line:
                    # DONE 줄의 fail 개수와 별개로, 상세 줄은 verify_lines 에 남는다.
                    pass
            elif "ERROR[" in line:
                result.error_lines.append(line)
            elif "WARNING[" in line:
                result.warning_lines.append(line)
    return result


def dump_registered_nodes(output_path: Path = NODE_DUMP_PATH) -> int:
    """VoxeLibre 가 등록한 노드 목록을 TSV 로 저장하고 개수를 반환한다."""
    result = run_headless(world_source=None, expect=None, keep_world_copy=True)
    try:
        if not result.finished or result.world_copy is None:
            raise RuntimeError("노드 덤프가 끝까지 실행되지 않았습니다:\n" + "\n".join(result.error_lines[:20]))
        dump_file = result.world_copy / "registered_nodes.tsv"
        output_path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(dump_file, output_path)
        return sum(1 for _ in output_path.open(encoding="utf-8"))
    finally:
        if result.world_copy is not None:
            shutil.rmtree(result.world_copy.parent, ignore_errors=True)


def main(argv: Optional[list[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="헤드리스 Luanti 검증 도구 (개발용)")
    subparsers = parser.add_subparsers(dest="command", required=True)
    subparsers.add_parser("dump-nodes", help="VoxeLibre 등록 노드 목록 덤프")
    check_parser = subparsers.add_parser("check-world", help="월드 복사본을 열어 기대 노드와 비교")
    check_parser.add_argument("world_dir", type=Path)
    check_parser.add_argument("expect_json", type=Path)
    arguments = parser.parse_args(argv)

    if arguments.command == "dump-nodes":
        count = dump_registered_nodes()
        print(f"노드 {count}개를 {NODE_DUMP_PATH} 에 저장했습니다.")
        return 0

    expect = json.loads(arguments.expect_json.read_text(encoding="utf-8"))
    result = run_headless(arguments.world_dir, expect)
    for line in result.verify_lines + result.error_lines[:30]:
        print(line)
    print(f"완료={result.finished} 성공={result.ok_count} 실패={result.fail_count} 오류줄={len(result.error_lines)}")
    return 0 if result.succeeded else 1


if __name__ == "__main__":
    sys.exit(main())
