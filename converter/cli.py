"""명령줄 실행 (창 없이 변환). 자동화/문제 재현/병렬 실행 점검용이다.

사용 예:
    python -m converter --save "C:\\Users\\me\\AppData\\Roaming\\.minecraft\\saves\\MyWorld" --output D:\\worlds --workers 2
"""

from __future__ import annotations

import argparse
import sys
import threading
from pathlib import Path
from typing import Optional

from .pipeline import (
    ConversionError, ConversionOptions, ProgressInfo, convert_world, describe_start_position_line, render_report_text,
    scan_world,
)
from .summary import build_scan_summary


def parse_y_offset(text: str) -> Optional[int]:
    """'auto'/'자동' -> None(자동), 그 밖에는 정수."""
    if text.strip().lower() in ("auto", "자동"):
        return None
    try:
        return int(text)
    except ValueError:
        raise argparse.ArgumentTypeError(f"auto 또는 정수여야 합니다: {text}") from None


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="python -m converter",
        description="마인크래프트 자바판 세이브를 Luanti(VoxeLibre) 새 월드로 변환합니다. 인자 없이 실행하면 창이 열립니다.",
    )
    parser.add_argument("--save", type=Path, help="마인크래프트 세이브 폴더 (region 폴더가 있는 곳)")
    parser.add_argument("--output", type=Path, help="새 월드 폴더를 만들 상위 폴더 (예: Luanti 의 worlds)")
    parser.add_argument("--name", default="", help="새 월드 이름 (기본: 세이브 이름)")
    parser.add_argument("--workers", type=int, default=1, help="병렬 작업 수 (기본 1)")
    parser.add_argument("--y-offset", type=parse_y_offset, default=None, metavar="auto|정수",
                        help="Y 오프셋 (기본 auto: 1.18+ 세이브는 +2, 1.18 미만은 -62)")
    parser.add_argument("--x-offset", type=int, default=0)
    parser.add_argument("--z-offset", type=int, default=0)
    parser.add_argument("--no-light", action="store_true", help="조명 계산을 끈다 (월드가 어두워짐)")
    parser.add_argument("--no-air-blocks", action="store_true", help="공기뿐인 맵블록은 기록하지 않는다")
    parser.add_argument("--summary-only", action="store_true", help="사전 점검 요약만 출력하고 끝낸다")
    return parser


def run_cli(arguments: Optional[list[str]] = None) -> int:
    parsed = build_parser().parse_args(arguments)
    if parsed.save is None or (parsed.output is None and not parsed.summary_only):
        print("--save 와 --output 이 모두 필요합니다. (--summary-only 는 --save 만 필요)", file=sys.stderr)
        return 2
    options = ConversionOptions(
        y_offset=parsed.y_offset, x_offset=parsed.x_offset, z_offset=parsed.z_offset, workers=parsed.workers,
        world_name=parsed.name, calculate_light=not parsed.no_light, write_air_blocks=not parsed.no_air_blocks,
    )
    try:
        scan = scan_world(parsed.save, options)
        print(build_scan_summary(scan, parsed.output, parsed.y_offset))
        if parsed.summary_only:
            return 0

        last_percent = -1

        def show_progress(info: ProgressInfo) -> None:
            nonlocal last_percent
            percent = int(info.fraction * 100)
            if percent != last_percent:
                last_percent = percent
                print(f"\r진행: {percent}% ({info.chunks_done}/{info.chunks_total} 청크)", end="", flush=True)

        report = convert_world(parsed.save, parsed.output, options, progress=show_progress, cancel=threading.Event(),
                               scan=scan)
        print()
        print(render_report_text(report))
        if report.start_position is not None:
            print(describe_start_position_line(report.start_position))
        return 0
    except ConversionError as error:
        print(file=sys.stderr)
        print("=" * 70, file=sys.stderr)
        print(f"오류: {error}", file=sys.stderr)
        print("=" * 70, file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("\n중단되었습니다.", file=sys.stderr)
        return 130
