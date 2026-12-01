"""legacy_blocks.json 생성 스크립트 (개발용, 변환할 때는 실행하지 않는다).

1.13 이전 세이브는 블록을 "숫자 ID + 메타데이터(0..15)"로 저장한다. 이를 1.13+ 블록 이름/상태로 바꾸는
대응표("flattening")를 손으로 만들지 않고, 오픈소스 데이터를 그대로 가져온다. (DEC-052)

    출처: PrismarineJS/minecraft-data  data/pc/common/legacy.json  (1.12.2 -> 1.13 블록 대응)
    라이선스: MIT (저장소 README 의 License 절. 저장소에 별도 LICENSE 파일은 없음)
    고정 커밋: 아래 SOURCE_COMMIT. 내려받은 파일의 SHA-256 이 SOURCE_SHA256 과 다르면 중단한다.

사용법 (프로젝트 루트에서):
    python -m converter.build_legacy_blocks            # 내려받아 converter/legacy_blocks.json 갱신
    python -m converter.build_legacy_blocks --source legacy.json   # 이미 받아 둔 파일로 생성

출력 형식 (legacy_blocks.json):
    {"_comment": ..., "source": {...}, "blocks": {"<숫자 ID>": {"<메타>": "minecraft:이름[속성=값,...]"}}}
    값 문자열은 원본 그대로 둔다. (해석은 converter/legacy_blocks.py)
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
import urllib.request
from pathlib import Path
from typing import Optional

SOURCE_REPOSITORY = "https://github.com/PrismarineJS/minecraft-data"
SOURCE_PATH = "data/pc/common/legacy.json"
SOURCE_COMMIT = "11fed0c9126d8a4f9a72ee4809f66d996f503688"
SOURCE_URL = f"https://raw.githubusercontent.com/PrismarineJS/minecraft-data/{SOURCE_COMMIT}/{SOURCE_PATH}"
SOURCE_SHA256 = "0d7aec9a3107a62e322f8839ea2b96d24e2945c461c7aa29c6a77f854609a2e9"
OUTPUT_PATH = Path(__file__).resolve().parent / "legacy_blocks.json"

MAX_BLOCK_ID = 4095   # Blocks(8비트) + Add(4비트)
MAX_META = 15


def download_source() -> bytes:
    with urllib.request.urlopen(SOURCE_URL, timeout=60) as response:
        return response.read()


def build_table(raw_source: bytes) -> dict:
    """원본 legacy.json 바이트 -> legacy_blocks.json 내용(dict). 형식이 다르면 ValueError."""
    digest = hashlib.sha256(raw_source).hexdigest()
    if digest != SOURCE_SHA256:
        raise ValueError(f"원본 파일의 SHA-256 이 다릅니다 (기대 {SOURCE_SHA256}, 실제 {digest}). "
                         "고정 커밋의 파일이 맞는지 확인하세요.")
    source_blocks = json.loads(raw_source.decode("utf-8"))["blocks"]

    grouped: dict[int, dict[int, str]] = {}
    for key, state in source_blocks.items():
        id_text, meta_text = key.split(":")
        block_id, meta = int(id_text), int(meta_text)
        if not (0 <= block_id <= MAX_BLOCK_ID and 0 <= meta <= MAX_META):
            raise ValueError(f"범위를 벗어난 항목: {key}")
        if not state.startswith("minecraft:"):
            raise ValueError(f"예상하지 못한 블록 이름: {key} -> {state}")
        grouped.setdefault(block_id, {})[meta] = state

    return {
        "_comment": (
            "1.13 이전 숫자 블록 ID:메타 -> 1.13+ 블록 상태 대응표. 손으로 고치지 말고 "
            "python -m converter.build_legacy_blocks 로 다시 만드세요. 출처/라이선스는 source 항목과 DOCS/LICENSES.md 참고."
        ),
        "source": {
            "repository": SOURCE_REPOSITORY,
            "path": SOURCE_PATH,
            "commit": SOURCE_COMMIT,
            "sha256": SOURCE_SHA256,
            "license": "MIT (minecraft-data README, License 절)",
            "covers": "Minecraft Java 1.12.2 블록 ID (1.2~1.12 세이브에 공통) -> 1.13 flattening 이름",
        },
        "entry_count": sum(len(metas) for metas in grouped.values()),
        "blocks": {
            str(block_id): {str(meta): grouped[block_id][meta] for meta in sorted(grouped[block_id])}
            for block_id in sorted(grouped)
        },
    }


def main(argv: Optional[list[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="legacy_blocks.json 생성 (개발용)")
    parser.add_argument("--source", type=Path, help="이미 내려받은 legacy.json 경로 (없으면 GitHub 에서 받음)")
    parser.add_argument("--output", type=Path, default=OUTPUT_PATH)
    arguments = parser.parse_args(argv)

    raw_source = arguments.source.read_bytes() if arguments.source else download_source()
    table = build_table(raw_source)
    arguments.output.write_text(json.dumps(table, ensure_ascii=False, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(f"{table['entry_count']}개 항목을 {arguments.output} 에 저장했습니다.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
