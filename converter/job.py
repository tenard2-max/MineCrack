"""GUI 가 쓰는 백그라운드 작업 실행기 (tkinter 비의존, 단독 테스트 가능).

tkinter 위젯은 메인 스레드에서만 만져야 하므로, 오래 걸리는 점검/변환은 별도 스레드에서 돌리고
결과를 queue.Queue 로 메인 스레드에 전달한다. GUI 는 after() 로 큐를 주기적으로 비운다.

메시지 종류 (JobMessage.kind):
    "log"       text
    "progress"  progress(ProgressInfo)
    "scan"      scan(ScanResult)           -- 사전 점검 완료
    "report"    report(ConversionReport)   -- 변환 완료(취소 포함)
    "error"     text, detail               -- 사용자에게 보여줄 오류 메시지(여러 줄 가능), detail = 개발용 traceback
    "finished"  (항상 마지막에 한 번)       -- 작업 스레드 종료 알림
"""

from __future__ import annotations

import queue
import threading
import traceback
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Optional

from .pipeline import (
    ConversionError, ConversionOptions, ConversionReport, ProgressInfo, ScanResult, convert_world, scan_world,
)


@dataclass
class JobMessage:
    kind: str
    text: str = ""
    detail: str = ""
    progress: Optional[ProgressInfo] = None
    scan: Optional[ScanResult] = None
    report: Optional[ConversionReport] = None


class BackgroundJob:
    """한 번에 하나만 실행되는 백그라운드 작업."""

    def __init__(self) -> None:
        self.messages: "queue.Queue[JobMessage]" = queue.Queue()
        self.cancel_event = threading.Event()
        self._thread: Optional[threading.Thread] = None
        self.last_scan: Optional[ScanResult] = None

    @property
    def running(self) -> bool:
        return self._thread is not None and self._thread.is_alive()

    def request_cancel(self) -> None:
        self.cancel_event.set()

    def join(self, timeout: Optional[float] = None) -> None:
        if self._thread is not None:
            self._thread.join(timeout)

    # -- 시작 -------------------------------------------------------------

    def start_scan(self, world_dir: Path, options: ConversionOptions) -> None:
        self._start(self._scan_task, world_dir, options)

    def start_convert(self, world_dir: Path, output_parent: Path, options: ConversionOptions) -> None:
        self._start(self._convert_task, world_dir, output_parent, options)

    def _start(self, target, *arguments: Any) -> None:
        if self.running:
            raise RuntimeError("이미 작업이 실행 중입니다.")
        self.cancel_event.clear()
        self._thread = threading.Thread(target=self._guarded, args=(target, *arguments), daemon=True)
        self._thread.start()

    def _guarded(self, target, *arguments: Any) -> None:
        """예외를 메시지로 바꿔 전달한다. 어떤 경우에도 마지막에 'finished' 를 보낸다."""
        try:
            target(*arguments)
        except ConversionError as error:
            self.messages.put(JobMessage("error", text=str(error)))
        except Exception as error:  # noqa: BLE001 - 스레드 밖으로 새면 GUI 가 영원히 '실행 중'으로 남는다
            self.messages.put(JobMessage(
                "error", text=f"예상하지 못한 오류: {type(error).__name__}: {error}", detail=traceback.format_exc()))
        finally:
            self.messages.put(JobMessage("finished"))

    # -- 작업 본문 ----------------------------------------------------------

    def _scan_task(self, world_dir: Path, options: ConversionOptions) -> None:
        self.messages.put(JobMessage("log", text=f"사전 점검 중: {world_dir}"))
        scan = scan_world(world_dir, options, cancel=self.cancel_event)
        self.last_scan = scan
        if self.cancel_event.is_set():
            self.messages.put(JobMessage("log", text="사전 점검이 취소되었습니다."))
            return
        self.messages.put(JobMessage("scan", scan=scan))

    def _convert_task(self, world_dir: Path, output_parent: Path, options: ConversionOptions) -> None:
        self.messages.put(JobMessage("log", text=f"변환 시작: {world_dir} -> {output_parent}"))
        # 점검 결과가 같은 세이브에 대한 것이면 재사용해 청크 목록 작성 시간을 아낀다.
        reusable = self.last_scan if self.last_scan and self.last_scan.world_dir == Path(world_dir) else None
        report = convert_world(
            world_dir, output_parent, options,
            progress=lambda info: self.messages.put(JobMessage("progress", progress=info)),
            cancel=self.cancel_event,
            scan=reusable,
        )
        self.messages.put(JobMessage("report", report=report))
