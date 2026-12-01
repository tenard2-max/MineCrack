"""사람이 읽는 요약 문장을 만드는 순수 함수 모음 (tkinter 에 의존하지 않아 테스트하기 쉽다).

GUI 의 "실행 전 요약"(청크 수, 예상 시간, 예상 디스크 용량)이 여기서 만들어진다.
"""

from __future__ import annotations

import shutil
from pathlib import Path
from typing import Optional

from .pipeline import ScanResult

# 예상 용량이 빈 공간의 이 비율을 넘으면 경고한다. (예상 오차와 SQLite 여유 공간을 고려)
DISK_SAFETY_RATIO = 0.8


def format_bytes(byte_count: float) -> str:
    """바이트 수를 1024 단위의 짧은 문자열로 바꾼다. 예: 1536 -> '1.5 KB'"""
    value = float(byte_count)
    for unit in ("B", "KB", "MB", "GB"):
        if abs(value) < 1024 or unit == "GB":
            return f"{int(value)} {unit}" if unit == "B" else f"{value:.1f} {unit}"
        value /= 1024
    return f"{value:.1f} GB"  # 도달하지 않는 줄 (타입 검사 만족용)


def format_duration(seconds: float) -> str:
    """초를 '1시간 2분', '3분 5초', '12초' 형태로 바꾼다."""
    total = max(0, int(round(seconds)))
    hours, remainder = divmod(total, 3600)
    minutes, secs = divmod(remainder, 60)
    if hours:
        return f"{hours}시간 {minutes}분"
    if minutes:
        return f"{minutes}분 {secs}초"
    return f"{secs}초"


def free_disk_bytes(path: Path) -> Optional[int]:
    """path 가 속한 드라이브의 빈 공간. 폴더가 아직 없으면 존재하는 가장 가까운 상위 폴더로 확인한다."""
    candidate = Path(path)
    while not candidate.exists():
        if candidate.parent == candidate:
            return None
        candidate = candidate.parent
    try:
        return shutil.disk_usage(candidate).free
    except OSError:
        return None


def describe_y_offset(scan: ScanResult, manual_y_offset: Optional[int] = None) -> str:
    """Y 오프셋 한 줄 설명. manual_y_offset 이 None 이면 자동 값을 쓴다는 뜻이다."""
    if manual_y_offset is None:
        return f"Y 오프셋: 자동 -> {scan.auto_y_offset:+d}  ({scan.auto_y_offset_reason})"
    return f"Y 오프셋: 직접 지정 {manual_y_offset:+d}  (자동이었다면 {scan.auto_y_offset:+d})"


def build_scan_summary(scan: ScanResult, output_parent: Optional[Path] = None,
                       manual_y_offset: Optional[int] = None) -> str:
    """사전 점검 결과를 여러 줄 요약으로 만든다."""
    level = scan.level
    lines = []
    if level.level_name:
        version = f" (마인크래프트 {level.version_name})" if level.version_name else ""
        lines.append(f"월드 이름: {level.level_name}{version}")
    lines.append(f"리전 파일: {len(scan.region_files)}개 ({format_bytes(scan.region_bytes)})")
    lines.append(f"청크 수: {scan.chunk_count:,}개  (한 청크 = 16x16 칸 기둥)")
    if scan.peeked_formats:
        formats = ", ".join(f"{name} {count}개" for name, count in sorted(scan.peeked_formats.items()))
        lines.append(f"청크 형식 (일부 확인): {formats}")
    if scan.is_legacy_world:
        lines.append("  1.18 미만 세이브입니다. 숫자 ID/옛 팔레트를 1.13+ 블록 이름으로 바꿔 변환합니다.")
    lines.append(describe_y_offset(scan, manual_y_offset))
    if scan.sampled_chunks:
        lines.append(f"예상 맵블록 수: 약 {scan.estimated_blocks:,}개")
        lines.append(f"예상 출력 용량: 약 {format_bytes(scan.estimated_bytes)}")
        lines.append(f"예상 소요 시간: 약 {format_duration(scan.estimated_seconds)}")
        lines.append(f"  (표본 {scan.sampled_chunks}개 청크로 추정한 값이라 지형에 따라 크게 틀릴 수 있습니다)")
    else:
        lines.append("예상치: 표본 계산을 건너뛰었습니다.")

    if output_parent is not None and scan.estimated_bytes:
        free = free_disk_bytes(output_parent)
        if free is not None:
            lines.append(f"출력 드라이브 빈 공간: {format_bytes(free)}")
            if scan.estimated_bytes > free * DISK_SAFETY_RATIO:
                lines.append("!! 경고: 예상 용량이 빈 공간에 비해 너무 큽니다. 다른 드라이브를 선택하세요.")
    for warning in scan.warnings:
        lines.append(f"주의: {warning}")
    return "\n".join(lines)
