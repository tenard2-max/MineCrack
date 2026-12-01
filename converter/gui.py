"""마인크래프트 자바판 -> Luanti 변환기 창 프로그램 (tkinter).

화면 구성: 세이브/출력 폴더 선택, 옵션, 사전 점검(요약), 시작/취소, 진행바, 로그.
오래 걸리는 작업은 BackgroundJob(스레드)에서 하고, 이 창은 after() 로 메시지 큐만 비운다.
(tkinter 위젯은 메인 스레드에서만 만질 수 있다.)

기본 UI 는 요구 사항대로 tkinter 이며 웹 UI 는 쓰지 않는다. (DEC-037)
"""

from __future__ import annotations

import os
import queue
import subprocess
import time
import tkinter as tk
from pathlib import Path
from tkinter import filedialog, messagebox, scrolledtext, ttk
from typing import Optional

from .job import BackgroundJob, JobMessage
from .luanti_paths import default_worlds_dir
from .mapblock import best_serialization_version
from .pipeline import (
    ConversionError, ConversionOptions, ConversionReport, ProgressInfo, describe_start_position_line,
    render_report_text,
)
from .summary import build_scan_summary, describe_y_offset, format_duration

POLL_INTERVAL_MS = 100
AUTO_TEXT = "자동"
SERIALIZATION_CHOICES = {"자동 (가능하면 29/zstd)": None, "28 (zlib, 호환용)": 28, "29 (zstd)": 29}
MAPGEN_CHOICES = ("singlenode", "v7", "flat")


def default_worker_count() -> int:
    """CPU 코어에서 하나를 남기고 최대 4개. (메모리 사용량과 SQLite 쓰기 병목을 고려한 보수적 기본값)"""
    return max(1, min(4, (os.cpu_count() or 2) - 1))


class ConverterApp:
    def __init__(self, root: tk.Tk) -> None:
        self.root = root
        self.job = BackgroundJob()
        self.started_at = 0.0
        self.last_report: Optional[ConversionReport] = None
        self._mode = "idle"  # idle | scanning | converting

        root.title("마인크래프트(Java) -> Luanti 월드 변환기")
        root.minsize(760, 640)
        root.protocol("WM_DELETE_WINDOW", self._on_close)

        self.world_dir_var = tk.StringVar()
        worlds_dir = default_worlds_dir()
        self.output_dir_var = tk.StringVar(value=str(worlds_dir) if worlds_dir else "")
        self.world_name_var = tk.StringVar()
        self.y_offset_var = tk.StringVar(value=AUTO_TEXT)
        self.y_offset_hint_var = tk.StringVar(value="(자동: 1.18+ 는 +2, 구버전은 -62)")
        self.x_offset_var = tk.StringVar(value="0")
        self.z_offset_var = tk.StringVar(value="0")
        self.workers_var = tk.StringVar(value=str(default_worker_count()))
        self.serialization_var = tk.StringVar(value=next(iter(SERIALIZATION_CHOICES)))
        self.mapgen_var = tk.StringVar(value="singlenode")
        self.air_blocks_var = tk.BooleanVar(value=True)
        self.light_var = tk.BooleanVar(value=True)
        self.creative_var = tk.BooleanVar(value=False)
        self.status_var = tk.StringVar(value="세이브 폴더를 선택하세요.")

        self._build_widgets()
        self._update_buttons()
        root.after(POLL_INTERVAL_MS, self._poll_messages)

    # -- 화면 만들기 --------------------------------------------------------

    def _build_widgets(self) -> None:
        frame = ttk.Frame(self.root, padding=10)
        frame.pack(fill=tk.BOTH, expand=True)
        frame.columnconfigure(1, weight=1)

        ttk.Label(frame, text="마인크래프트 세이브 폴더").grid(row=0, column=0, sticky="w", pady=3)
        ttk.Entry(frame, textvariable=self.world_dir_var).grid(row=0, column=1, sticky="ew", padx=6)
        self.world_browse_button = ttk.Button(frame, text="찾아보기...", command=self._choose_world_dir)
        self.world_browse_button.grid(row=0, column=2)

        ttk.Label(frame, text="출력 폴더 (Luanti worlds)").grid(row=1, column=0, sticky="w", pady=3)
        ttk.Entry(frame, textvariable=self.output_dir_var).grid(row=1, column=1, sticky="ew", padx=6)
        self.output_browse_button = ttk.Button(frame, text="찾아보기...", command=self._choose_output_dir)
        self.output_browse_button.grid(row=1, column=2)

        ttk.Label(frame, text="새 월드 이름").grid(row=2, column=0, sticky="w", pady=3)
        ttk.Entry(frame, textvariable=self.world_name_var).grid(row=2, column=1, sticky="ew", padx=6)
        ttk.Label(frame, text="(비우면 세이브 이름 사용)").grid(row=2, column=2, sticky="w")

        options = ttk.LabelFrame(frame, text="옵션 (기본값 그대로 쓰면 됩니다)", padding=8)
        options.grid(row=3, column=0, columnspan=3, sticky="ew", pady=8)
        self._build_option_widgets(options)

        buttons = ttk.Frame(frame)
        buttons.grid(row=4, column=0, columnspan=3, sticky="ew")
        self.scan_button = ttk.Button(buttons, text="1. 사전 점검 (요약 보기)", command=self._start_scan)
        self.scan_button.pack(side=tk.LEFT)
        self.start_button = ttk.Button(buttons, text="2. 변환 시작", command=self._start_convert)
        self.start_button.pack(side=tk.LEFT, padx=6)
        self.cancel_button = ttk.Button(buttons, text="취소", command=self._cancel)
        self.cancel_button.pack(side=tk.LEFT)
        self.open_button = ttk.Button(buttons, text="결과 폴더 열기", command=self._open_output_dir)
        self.open_button.pack(side=tk.RIGHT)
        self.luanti_button = ttk.Button(buttons, text="Luanti 에서 열기", command=self._open_in_luanti)
        self.luanti_button.pack(side=tk.RIGHT, padx=6)

        ttk.Label(frame, text="실행 전 요약").grid(row=5, column=0, sticky="nw", pady=(10, 0))
        self.summary_text = tk.Text(frame, height=8, wrap="word", state="disabled", background="#f6f6f6")
        self.summary_text.grid(row=5, column=1, columnspan=2, sticky="ew", pady=(10, 0), padx=6)

        self.progress = ttk.Progressbar(frame, mode="determinate", maximum=100)
        self.progress.grid(row=6, column=0, columnspan=3, sticky="ew", pady=(10, 2))
        ttk.Label(frame, textvariable=self.status_var).grid(row=7, column=0, columnspan=3, sticky="w")

        ttk.Label(frame, text="로그").grid(row=8, column=0, sticky="w", pady=(8, 0))
        self.log_text = scrolledtext.ScrolledText(frame, height=14, wrap="word", state="disabled")
        self.log_text.grid(row=9, column=0, columnspan=3, sticky="nsew")
        frame.rowconfigure(9, weight=1)

    def _build_option_widgets(self, parent: ttk.LabelFrame) -> None:
        def add_entry(row: int, column: int, label: str, variable: tk.StringVar, width: int = 7) -> None:
            ttk.Label(parent, text=label).grid(row=row, column=column, sticky="w", padx=(0, 4), pady=2)
            ttk.Entry(parent, textvariable=variable, width=width).grid(row=row, column=column + 1, sticky="w", padx=(0, 14))

        ttk.Label(parent, text="Y 오프셋").grid(row=0, column=0, sticky="w", padx=(0, 4), pady=2)
        ttk.Combobox(parent, textvariable=self.y_offset_var, values=(AUTO_TEXT, "2", "-62"), width=6).grid(
            row=0, column=1, sticky="w", padx=(0, 14))
        add_entry(0, 2, "X 오프셋(16배수)", self.x_offset_var)
        add_entry(0, 4, "Z 오프셋(16배수)", self.z_offset_var)
        add_entry(1, 0, "병렬 작업 수", self.workers_var)
        ttk.Label(parent, textvariable=self.y_offset_hint_var, foreground="#555555").grid(
            row=4, column=0, columnspan=7, sticky="w")

        ttk.Label(parent, text="맵블록 형식").grid(row=1, column=2, sticky="w", pady=2)
        ttk.Combobox(parent, textvariable=self.serialization_var, values=list(SERIALIZATION_CHOICES),
                     state="readonly", width=22).grid(row=1, column=3, columnspan=2, sticky="w")
        ttk.Label(parent, text="맵젠").grid(row=1, column=5, sticky="w", padx=(10, 4))
        ttk.Combobox(parent, textvariable=self.mapgen_var, values=MAPGEN_CHOICES, width=11).grid(row=1, column=6, sticky="w")

        ttk.Checkbutton(parent, text="조명 계산 (끄면 월드가 어두움)", variable=self.light_var).grid(
            row=2, column=0, columnspan=3, sticky="w")
        ttk.Checkbutton(parent, text="공기뿐인 맵블록도 기록 (끄면 용량 감소, 하늘이 비어 보일 수 있음)",
                        variable=self.air_blocks_var).grid(row=2, column=3, columnspan=4, sticky="w")
        ttk.Checkbutton(parent, text="크리에이티브 모드로 시작", variable=self.creative_var).grid(
            row=3, column=0, columnspan=3, sticky="w")

    # -- 입력 수집 ----------------------------------------------------------

    @staticmethod
    def _parse_int(text: str, label: str) -> int:
        try:
            return int(text.strip())
        except ValueError:
            raise ConversionError(f"'{label}' 값은 정수여야 합니다: '{text}'") from None

    def _parse_y_offset(self) -> Optional[int]:
        """'자동'(또는 빈칸) -> None, 숫자 -> 그 값."""
        text = self.y_offset_var.get().strip()
        if text in ("", AUTO_TEXT, "auto"):
            return None
        return self._parse_int(text, "Y 오프셋")

    def _collect_options(self) -> ConversionOptions:
        options = ConversionOptions(
            y_offset=self._parse_y_offset(),
            x_offset=self._parse_int(self.x_offset_var.get(), "X 오프셋"),
            z_offset=self._parse_int(self.z_offset_var.get(), "Z 오프셋"),
            mapgen_name=self.mapgen_var.get().strip() or "singlenode",
            write_air_blocks=self.air_blocks_var.get(),
            serialization_version=SERIALIZATION_CHOICES.get(self.serialization_var.get()),
            workers=self._parse_int(self.workers_var.get(), "병렬 작업 수"),
            world_name=self.world_name_var.get().strip(),
            creative_mode=self.creative_var.get(),
            calculate_light=self.light_var.get(),
        )
        options.validate()
        if options.serialization_version == 29 and best_serialization_version() < 29:
            raise ConversionError("이 파이썬 환경에서는 zstd 를 쓸 수 없어 29 형식을 선택할 수 없습니다. "
                                  "'zstandard' 패키지를 설치하거나 '자동'/'28' 을 선택하세요.")
        return options

    def _collect_paths(self) -> tuple[Path, Path]:
        world = self.world_dir_var.get().strip()
        output = self.output_dir_var.get().strip()
        if not world:
            raise ConversionError("마인크래프트 세이브 폴더를 선택하세요.")
        if not output:
            raise ConversionError("출력 폴더를 선택하세요. (Luanti 의 worlds 폴더를 권장)")
        return Path(world), Path(output)

    # -- 버튼 동작 ----------------------------------------------------------

    def _choose_world_dir(self) -> None:
        chosen = filedialog.askdirectory(title="마인크래프트 세이브 폴더 선택 (level.dat 과 region 폴더가 있는 곳)")
        if chosen:
            self.world_dir_var.set(chosen)
            self._set_summary("")
            self.status_var.set("'사전 점검'을 눌러 변환량을 확인하세요.")

    def _choose_output_dir(self) -> None:
        chosen = filedialog.askdirectory(title="출력 폴더 선택 (여기에 새 월드 폴더가 만들어집니다)")
        if chosen:
            self.output_dir_var.set(chosen)

    def _start_scan(self) -> None:
        try:
            world_dir, _ = self._collect_paths_for_scan()
            options = self._collect_options()
        except ConversionError as error:
            messagebox.showerror("입력 확인", str(error))
            return
        self._set_mode("scanning")
        self._set_summary("점검 중입니다...")
        self.job.start_scan(world_dir, options)

    def _collect_paths_for_scan(self) -> tuple[Path, Optional[Path]]:
        world = self.world_dir_var.get().strip()
        if not world:
            raise ConversionError("마인크래프트 세이브 폴더를 선택하세요.")
        output = self.output_dir_var.get().strip()
        return Path(world), Path(output) if output else None

    def _start_convert(self) -> None:
        try:
            world_dir, output_parent = self._collect_paths()
            options = self._collect_options()
        except ConversionError as error:
            messagebox.showerror("입력 확인", str(error))
            return
        self._set_mode("converting")
        self.last_report = None
        self.progress["value"] = 0
        self.started_at = time.perf_counter()
        self.job.start_convert(world_dir, output_parent, options)

    def _cancel(self) -> None:
        if self.job.running:
            self.job.request_cancel()
            self.status_var.set("취소하는 중... (현재 작업 묶음이 끝나면 멈춥니다)")
            self.cancel_button.state(["disabled"])

    def _open_output_dir(self) -> None:
        target = self.last_report.output_dir if self.last_report else Path(self.output_dir_var.get().strip() or ".")
        if target.exists() and hasattr(os, "startfile"):
            os.startfile(target)  # type: ignore[attr-defined]  # Windows 전용
        else:
            messagebox.showinfo("폴더 열기", f"폴더: {target}")

    def _open_in_luanti(self) -> None:
        """변환된 월드를 Luanti 에서 바로 연다. 실행 도우미 tools/start_luanti.ps1 을 호출한다."""
        if not self.last_report or self.last_report.cancelled:
            messagebox.showinfo("Luanti 열기", "먼저 변환을 완료하세요.")
            return
        project_root = Path(__file__).resolve().parent.parent
        helper = project_root / "tools" / "start_luanti.ps1"
        world_name = self.last_report.output_dir.name
        subprocess.Popen(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(helper),
             "-World", world_name, "-GameId", "VoxeLibre"],
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
        self.status_var.set(f"Luanti 실행: {world_name}")

    def _on_close(self) -> None:
        if self.job.running:
            if not messagebox.askyesno("종료", "작업이 실행 중입니다. 취소하고 종료할까요?\n(만들던 월드는 삭제됩니다)"):
                return
            self.job.request_cancel()
            self.job.join(timeout=30)
        self.root.destroy()

    # -- 상태 갱신 ----------------------------------------------------------

    def _set_mode(self, mode: str) -> None:
        self._mode = mode
        self._update_buttons()

    def _update_buttons(self) -> None:
        busy = self._mode != "idle"
        for button in (self.scan_button, self.start_button, self.world_browse_button, self.output_browse_button):
            button.state(["disabled"] if busy else ["!disabled"])
        self.cancel_button.state(["!disabled"] if busy else ["disabled"])
        result_ready = bool(self.last_report) and not self.last_report.cancelled and not busy
        self.open_button.state(["!disabled"] if result_ready else ["disabled"])
        self.luanti_button.state(["!disabled"] if result_ready else ["disabled"])

    def _set_summary(self, text: str) -> None:
        self.summary_text.configure(state="normal")
        self.summary_text.delete("1.0", tk.END)
        self.summary_text.insert(tk.END, text)
        self.summary_text.configure(state="disabled")

    def _append_log(self, text: str) -> None:
        self.log_text.configure(state="normal")
        self.log_text.insert(tk.END, f"[{time.strftime('%H:%M:%S')}] {text}\n")
        self.log_text.see(tk.END)
        self.log_text.configure(state="disabled")

    def _poll_messages(self) -> None:
        while True:
            try:
                message = self.job.messages.get_nowait()
            except queue.Empty:
                break
            try:
                self._handle_message(message)
            except Exception as error:  # noqa: BLE001 - 화면 처리 오류가 폴링 루프를 죽이지 않게 로그로 남긴다
                self._append_log(f"화면 갱신 중 오류({message.kind}): {type(error).__name__}: {error}")
        self.root.after(POLL_INTERVAL_MS, self._poll_messages)

    def _handle_message(self, message: JobMessage) -> None:
        if message.kind == "log":
            self._append_log(message.text)
        elif message.kind == "progress" and message.progress is not None:
            self._show_progress(message.progress)
        elif message.kind == "scan" and message.scan is not None:
            output = self.output_dir_var.get().strip()
            manual_y_offset = self._parse_y_offset()
            self._set_summary(build_scan_summary(message.scan, Path(output) if output else None, manual_y_offset))
            self.y_offset_hint_var.set(describe_y_offset(message.scan, manual_y_offset))
            if not self.world_name_var.get().strip() and message.scan.level.level_name:
                self.world_name_var.set(message.scan.level.level_name)
            self.status_var.set("점검 완료. 내용을 확인하고 '변환 시작'을 누르세요.")
            self._append_log(f"점검 완료: 청크 {message.scan.chunk_count:,}개")
        elif message.kind == "report" and message.report is not None:
            self._show_report(message.report)
        elif message.kind == "error":
            self._append_log("오류: " + message.text + (f"\n{message.detail}" if message.detail else ""))
            first_line = message.text.splitlines()[0] if message.text else "알 수 없는 오류"
            self.status_var.set(f"오류: {first_line}")
            # 이유와 대처법이 여러 줄로 오므로 첫 줄만 보여 주지 않는다. (traceback 은 detail 로 분리되어 로그에만 남음)
            messagebox.showerror("변환할 수 없습니다", message.text or "알 수 없는 오류")
        elif message.kind == "finished":
            self._set_mode("idle")

    def _show_progress(self, info: ProgressInfo) -> None:
        percent = info.fraction * 100
        self.progress["value"] = percent
        elapsed = time.perf_counter() - self.started_at
        remaining = ""
        if info.chunks_done and info.fraction > 0.01:
            remaining = f" · 남은 시간 약 {format_duration(elapsed / info.fraction - elapsed)}"
        self.status_var.set(
            f"{info.chunks_done:,} / {info.chunks_total:,} 청크 ({percent:.1f}%) · 맵블록 {info.blocks_written:,}개"
            f" · 경과 {format_duration(elapsed)}{remaining}"
        )

    def _show_report(self, report: ConversionReport) -> None:
        self.last_report = report
        if report.cancelled:
            self.progress["value"] = 0
            self.status_var.set("취소되었습니다. 만들던 월드는 삭제했습니다.")
            self._append_log("변환이 취소되었습니다. (부분 결과는 삭제됨)")
            return
        self.progress["value"] = 100
        self.status_var.set(f"완료: {report.output_dir}")
        self._append_log(render_report_text(report))
        start_hint = ""
        if report.start_position is not None:
            start_hint = describe_start_position_line(report.start_position) + "\n"
        spawn_hint = ""
        if report.luanti_spawn is not None:
            x, y, z = report.luanti_spawn
            spawn_hint = f"원래 스폰 위치로 가려면 게임 채팅에: /teleport {x} {y + 1} {z}\n\n"
        messagebox.showinfo(
            "변환 완료",
            f"새 월드를 만들었습니다:\n{report.output_dir}\n\n"
            f"Y 오프셋 {report.options.y_offset:+d}, 변환한 블록 {report.stats.nodes_converted:,}개\n"
            f"{start_hint}"
            f"{spawn_hint}"
            "Luanti 를 실행하면 '월드 선택' 목록에 보입니다.\n"
            "자세한 내용은 월드 폴더의 CONVERSION_REPORT.txt 를 참고하세요.",
        )


def main() -> int:
    root = tk.Tk()
    ConverterApp(root)
    root.mainloop()
    return 0
