"""명령줄 진입점 테스트. `python -m converter` 를 실제 프로세스로 실행해 spawn 방식 병렬 처리까지 확인한다."""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from converter.tests.synthetic import make_save

PROJECT_ROOT = Path(__file__).resolve().parents[2]
STONE = ("minecraft:stone", {})


def run_module(*arguments: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, "-m", "converter", *arguments],
        cwd=PROJECT_ROOT, capture_output=True, text=True, encoding="utf-8", timeout=120,
    )


class CommandLineTest(unittest.TestCase):
    def setUp(self) -> None:
        self._temp = tempfile.TemporaryDirectory()
        self.addCleanup(self._temp.cleanup)
        self.root = Path(self._temp.name)

    def test_convert_with_two_worker_processes(self) -> None:
        make_save(self.root / "save", {(cx, 0): {(cx * 16, 64, 0): STONE} for cx in (0, 32, 64)})
        result = run_module("--save", str(self.root / "save"), "--output", str(self.root / "out"), "--workers", "2")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("변환됨 3", result.stdout)
        self.assertTrue((self.root / "out" / "합성월드" / "map.sqlite").is_file())

    def test_summary_only_creates_nothing(self) -> None:
        make_save(self.root / "save", {(0, 0): {(0, 64, 0): STONE}})
        result = run_module("--save", str(self.root / "save"), "--summary-only")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("청크 수: 1개", result.stdout)

    def test_bad_save_folder_returns_error_code(self) -> None:
        result = run_module("--save", str(self.root / "missing"), "--output", str(self.root / "out"))
        self.assertEqual(result.returncode, 1)
        self.assertIn("세이브 폴더가 없습니다", result.stderr)

    def test_zero_node_conversion_fails_without_creating_world(self) -> None:
        from converter.tests.synthetic import build_chunk, build_section, write_region_file
        write_region_file(self.root / "save" / "region" / "r.0.0.mca", {
            (0, 0): build_chunk(0, 0, [build_section(sy) for sy in range(-4, 20)])})
        result = run_module("--save", str(self.root / "save"), "--output", str(self.root / "out"), "--name", "empty")
        self.assertEqual(result.returncode, 1)
        self.assertIn("0개", result.stderr)
        self.assertIn("대처법", result.stderr)
        self.assertFalse((self.root / "out" / "empty").exists())

    def test_missing_arguments(self) -> None:
        self.assertEqual(run_module("--save", str(self.root)).returncode, 2)


if __name__ == "__main__":
    unittest.main()
