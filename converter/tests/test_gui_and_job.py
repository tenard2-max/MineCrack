"""요약 문장, 백그라운드 작업, 창 프로그램(헤드리스 스모크) 테스트."""

import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

from converter.job import BackgroundJob, JobMessage
from converter.pipeline import ConversionOptions, scan_world
from converter.summary import build_scan_summary, format_bytes, format_duration
from converter.tests.synthetic import (
    build_old_format_chunk, build_unsupported_chunk, make_numeric_save, make_save, write_region_file,
)

STONE = ("minecraft:stone", {})


def drain(job: BackgroundJob, timeout: float = 60.0) -> list:
    """'finished' 메시지가 올 때까지 메시지를 모은다."""
    messages: list[JobMessage] = []
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        message = job.messages.get(timeout=timeout)
        messages.append(message)
        if message.kind == "finished":
            return messages
    raise AssertionError("작업이 제한 시간 안에 끝나지 않았습니다")


class FormatTest(unittest.TestCase):
    def test_format_bytes(self) -> None:
        self.assertEqual(format_bytes(0), "0 B")
        self.assertEqual(format_bytes(1023), "1023 B")
        self.assertEqual(format_bytes(1536), "1.5 KB")
        self.assertEqual(format_bytes(5 * 1024 ** 2), "5.0 MB")
        self.assertEqual(format_bytes(3 * 1024 ** 3), "3.0 GB")
        self.assertEqual(format_bytes(5000 * 1024 ** 3), "5000.0 GB")

    def test_format_duration(self) -> None:
        self.assertEqual(format_duration(0), "0초")
        self.assertEqual(format_duration(12.4), "12초")
        self.assertEqual(format_duration(185), "3분 5초")
        self.assertEqual(format_duration(3700), "1시간 1분")
        self.assertEqual(format_duration(-5), "0초")


class SummaryTest(unittest.TestCase):
    def test_summary_contains_chunk_count_time_and_disk(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            save = Path(directory) / "save"
            make_save(save, {(cx, 0): {(cx * 16, 64, 0): STONE} for cx in range(4)})
            scan = scan_world(save)
            summary = build_scan_summary(scan, Path(directory))
        self.assertIn("청크 수: 4개", summary)
        self.assertIn("예상 출력 용량", summary)
        self.assertIn("예상 소요 시간", summary)
        self.assertIn("빈 공간", summary)
        self.assertIn("합성월드", summary)

    def test_summary_shows_auto_y_offset_for_legacy_world(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            save = Path(directory) / "save"
            make_numeric_save(save, {(0, 0): {(0, 64, 0): (1, 0)}})
            scan = scan_world(save)
            self.assertIn("Y 오프셋: 자동 -> -62", build_scan_summary(scan))
            self.assertIn("1.18 미만 세이브", build_scan_summary(scan))
            self.assertIn("직접 지정 +5", build_scan_summary(scan, manual_y_offset=5))

    def test_summary_warns_when_disk_is_too_small(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            save = Path(directory) / "save"
            make_save(save, {(0, 0): {(0, 64, 0): STONE}})
            scan = scan_world(save)
            scan.estimated_bytes = 10 ** 18
            self.assertIn("경고", build_scan_summary(scan, Path(directory)))


class BackgroundJobTest(unittest.TestCase):
    def setUp(self) -> None:
        self._temp = tempfile.TemporaryDirectory()
        self.addCleanup(self._temp.cleanup)
        self.root = Path(self._temp.name)

    def test_scan_then_convert_messages(self) -> None:
        make_save(self.root / "save", {(cx, 0): {(cx * 16, 64, 0): STONE} for cx in range(3)})
        job = BackgroundJob()
        job.start_scan(self.root / "save", ConversionOptions())
        scan_messages = drain(job)
        self.assertEqual([m.kind for m in scan_messages if m.kind != "log"], ["scan", "finished"])
        job.join()

        job.start_convert(self.root / "save", self.root / "out", ConversionOptions())
        convert_messages = drain(job)
        kinds = [m.kind for m in convert_messages]
        self.assertIn("progress", kinds)
        self.assertEqual(kinds[-2:], ["report", "finished"])
        report = convert_messages[-2].report
        self.assertFalse(report.cancelled)
        self.assertEqual(report.stats.chunks_converted, 3)
        self.assertTrue((report.output_dir / "map.sqlite").is_file())

    def test_user_facing_errors_become_error_messages(self) -> None:
        (self.root / "empty").mkdir()
        job = BackgroundJob()
        job.start_scan(self.root / "empty", ConversionOptions())
        messages = drain(job)
        errors = [m for m in messages if m.kind == "error"]
        self.assertEqual(len(errors), 1)
        self.assertIn("region", errors[0].text)
        self.assertEqual(messages[-1].kind, "finished")

    def test_unexpected_exceptions_are_reported_and_job_finishes(self) -> None:
        job = BackgroundJob()
        with mock.patch("converter.job.scan_world", side_effect=RuntimeError("boom")):
            job.start_scan(self.root, ConversionOptions())
            messages = drain(job)
        self.assertTrue(any(m.kind == "error" and "boom" in m.text for m in messages))
        self.assertEqual(messages[-1].kind, "finished")
        job.join()
        self.assertFalse(job.running)

    def test_cannot_start_two_jobs_at_once(self) -> None:
        make_save(self.root / "save", {(0, 0): {(0, 64, 0): STONE}})
        job = BackgroundJob()
        gate_open = False

        def slow_scan(*arguments, **keywords):
            while not gate_open:
                time.sleep(0.01)
            raise RuntimeError("end")

        with mock.patch("converter.job.scan_world", side_effect=slow_scan):
            job.start_scan(self.root / "save", ConversionOptions())
            with self.assertRaises(RuntimeError):
                job.start_scan(self.root / "save", ConversionOptions())
            gate_open = True
            drain(job)

    def test_cancel_during_convert_reports_cancelled(self) -> None:
        make_save(self.root / "save", {(cx, 0): {(cx * 16, 64, 0): STONE} for cx in (0, 32, 64, 96)})
        job = BackgroundJob()
        job.request_cancel()  # 시작 전 취소 요청은 start 에서 초기화되므로, 진행 중 취소를 흉내 낸다
        job.start_convert(self.root / "save", self.root / "out", ConversionOptions(world_name="c"))
        original_put = job.messages.put

        def cancel_on_first_progress(message):
            if message.kind == "progress" and message.progress.chunks_done >= 1:
                job.request_cancel()
            original_put(message)

        job.messages.put = cancel_on_first_progress  # type: ignore[method-assign]
        messages = drain(job)
        report = [m.report for m in messages if m.kind == "report"][0]
        self.assertTrue(report.cancelled)
        self.assertFalse((self.root / "out" / "c").exists())

    def test_unreadable_world_gives_clear_message(self) -> None:
        write_region_file(self.root / "save" / "region" / "r.0.0.mca", {(0, 0): build_unsupported_chunk(0, 0)})
        job = BackgroundJob()
        job.start_scan(self.root / "save", ConversionOptions())
        errors = [m.text for m in drain(job) if m.kind == "error"]
        self.assertTrue(errors and "해석할 수 없는 형식" in errors[0])

    def test_convert_without_scan_reports_error_and_creates_no_world(self) -> None:
        # ORD-029: '사전 점검'을 누르지 않고 곧바로 '변환 시작'을 눌러도 빈 월드가 생기면 안 된다
        write_region_file(self.root / "save" / "region" / "r.0.0.mca", {(0, 0): build_old_format_chunk(0, 0)})
        job = BackgroundJob()
        job.start_convert(self.root / "save", self.root / "out", ConversionOptions(world_name="x"))
        messages = drain(job)
        self.assertFalse(any(m.kind == "report" for m in messages))
        errors = [m for m in messages if m.kind == "error"]
        self.assertEqual(len(errors), 1)
        self.assertEqual(errors[0].detail, "")   # 사용자용 오류에는 traceback 을 붙이지 않는다
        self.assertFalse((self.root / "out" / "x").exists())


def tk_available() -> bool:
    try:
        import tkinter
        root = tkinter.Tk()
        root.destroy()
        return True
    except Exception:  # noqa: BLE001 - 디스플레이가 없는 환경 등
        return False


@unittest.skipUnless(tk_available(), "tkinter 창을 만들 수 없는 환경이라 건너뜀")
class GuiSmokeTest(unittest.TestCase):
    def setUp(self) -> None:
        import tkinter
        from converter import gui
        self.gui = gui
        self._temp = tempfile.TemporaryDirectory()
        self.addCleanup(self._temp.cleanup)
        self.root_dir = Path(self._temp.name)
        self.tk_root = tkinter.Tk()
        self.tk_root.withdraw()
        self.addCleanup(self._destroy)
        patcher = mock.patch.multiple(
            gui.messagebox, showerror=mock.DEFAULT, showinfo=mock.DEFAULT, askyesno=mock.DEFAULT)
        self.dialogs = patcher.start()
        self.addCleanup(patcher.stop)
        self.app = gui.ConverterApp(self.tk_root)

    def _destroy(self) -> None:
        try:
            self.tk_root.destroy()
        except Exception:  # noqa: BLE001
            pass

    def pump_until_idle(self, timeout: float = 60.0) -> None:
        deadline = time.monotonic() + timeout
        self.tk_root.update()
        time.sleep(0.05)
        while time.monotonic() < deadline:
            self.tk_root.update()
            if self.app._mode == "idle":
                return
            time.sleep(0.02)
        self.fail("GUI 작업이 끝나지 않았습니다")

    def test_scan_then_convert_flow(self) -> None:
        make_save(self.root_dir / "save", {(cx, 0): {(cx * 16, 64, 0): STONE} for cx in range(3)})
        self.app.world_dir_var.set(str(self.root_dir / "save"))
        self.app.output_dir_var.set(str(self.root_dir / "out"))

        self.app._start_scan()
        self.pump_until_idle()
        summary = self.app.summary_text.get("1.0", "end")
        self.assertIn("청크 수: 3개", summary)
        self.assertEqual(self.app.world_name_var.get(), "합성월드")   # 세이브 이름으로 자동 채움

        self.app._start_convert()
        self.pump_until_idle()
        self.dialogs["showerror"].assert_not_called()
        self.dialogs["showinfo"].assert_called_once()
        self.assertEqual(float(self.app.progress["value"]), 100.0)
        self.assertTrue((self.root_dir / "out" / "합성월드" / "map.sqlite").is_file())
        self.assertIn("변환 보고서", self.app.log_text.get("1.0", "end"))

    def test_invalid_input_shows_error_and_does_not_start(self) -> None:
        self.app._start_scan()
        self.dialogs["showerror"].assert_called_once()
        self.assertFalse(self.app.job.running)

        self.dialogs["showerror"].reset_mock()
        self.app.world_dir_var.set(str(self.root_dir))
        self.app.y_offset_var.set("abc")
        self.app._start_scan()
        self.assertIn("Y 오프셋", self.dialogs["showerror"].call_args.args[1])

    def test_y_offset_auto_by_default_and_manual_value(self) -> None:
        self.assertEqual(self.app.y_offset_var.get(), "자동")
        self.assertIsNone(self.app._collect_options().y_offset)
        self.app.y_offset_var.set("-62")
        self.assertEqual(self.app._collect_options().y_offset, -62)

    def test_legacy_world_scan_shows_auto_offset_and_converts(self) -> None:
        make_numeric_save(self.root_dir / "save", {(0, 0): {(0, 0, 0): (7, 0), (0, 64, 0): (35, 14)}})
        self.app.world_dir_var.set(str(self.root_dir / "save"))
        self.app.output_dir_var.set(str(self.root_dir / "out"))
        self.app._start_scan()
        self.pump_until_idle()
        self.assertIn("-62", self.app.y_offset_hint_var.get())
        self.app._start_convert()
        self.pump_until_idle()
        self.dialogs["showerror"].assert_not_called()
        self.assertEqual(self.app.last_report.options.y_offset, -62)
        self.assertIn("/teleport 0 9 -1", self.dialogs["showinfo"].call_args.args[1])
        # 시작 위치(ORD-030): 스폰 기둥의 맨 위 노드(양털, Luanti y=2) 바로 위
        self.assertIn("시작 위치: (0, 3, -1) (첫 접속 시 자동으로 여기서 시작)", self.dialogs["showinfo"].call_args.args[1])

    def test_buttons_follow_mode(self) -> None:
        self.assertIn("disabled", self.app.cancel_button.state())
        self.app._set_mode("converting")
        self.assertIn("disabled", self.app.start_button.state())
        self.assertNotIn("disabled", self.app.cancel_button.state())
        self.app._set_mode("idle")
        self.assertNotIn("disabled", self.app.start_button.state())

    def test_zero_node_conversion_shows_full_reason_dialog(self) -> None:
        from converter.tests.synthetic import build_chunk, build_section
        write_region_file(self.root_dir / "save" / "region" / "r.0.0.mca", {
            (0, 0): build_chunk(0, 0, [build_section(sy) for sy in range(-4, 20)])})
        self.app.world_dir_var.set(str(self.root_dir / "save"))
        self.app.output_dir_var.set(str(self.root_dir / "out"))
        self.app.world_name_var.set("empty")
        self.app._start_convert()
        self.pump_until_idle()
        self.dialogs["showerror"].assert_called_once()
        shown = self.dialogs["showerror"].call_args.args[1]
        self.assertIn("0개", shown)
        self.assertIn("대처법", shown)        # 첫 줄만이 아니라 이유/대처법 전체를 보여 준다
        self.dialogs["showinfo"].assert_not_called()
        self.assertFalse((self.root_dir / "out" / "empty").exists())

    def test_missing_world_folder_reports_error_in_log(self) -> None:
        self.app.world_dir_var.set(str(self.root_dir / "nope"))
        self.app._start_scan()
        self.pump_until_idle()
        self.dialogs["showerror"].assert_called_once()
        self.assertIn("오류", self.app.log_text.get("1.0", "end"))


if __name__ == "__main__":
    unittest.main()
