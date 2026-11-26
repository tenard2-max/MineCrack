"""VoxeLibre 소스에서 노드 이름 후보가 실제로 존재하는지 검증하는 개발 보조 도구.

사용법:
    python tools/verify_nodes.py third_party/VoxeLibre mcl_core:stone mcl_torches:torch ...

각 후보에 대해 다음을 출력한다.
- DIRECT : register_node("이름" 형태로 직접 등록된 경우 (확실)
- MENTION: 소스 어딘가에 문자열로만 등장하는 경우 (헬퍼 등록 가능성, 수동 확인 필요)
- MISSING: 소스 어디에도 없는 경우 (별칭 표에서 수정 필요)
"""
import re
import sys
from pathlib import Path


def load_lua_sources(root: Path) -> dict[Path, str]:
    """root 아래 모든 .lua 파일을 읽어 {경로: 내용}으로 반환한다."""
    sources: dict[Path, str] = {}
    for path in root.rglob("*.lua"):
        try:
            sources[path] = path.read_text(encoding="utf-8", errors="replace")
        except OSError as error:
            print(f"[경고] 읽기 실패: {path} ({error})", file=sys.stderr)
    return sources


def classify(name: str, sources: dict[Path, str], root: Path) -> tuple[str, list[str]]:
    """노드 이름 하나의 존재 여부를 분류한다."""
    direct_pattern = re.compile(
        r"register_(?:node|craftitem|tool)(?:_alias)?\(\s*[\"']:?" + re.escape(name) + r"[\"']"
    )
    quoted = f'"{name}"'
    quoted_single = f"'{name}'"
    direct_hits: list[str] = []
    mention_hits: list[str] = []
    for path, text in sources.items():
        relative = str(path.relative_to(root))
        if direct_pattern.search(text):
            direct_hits.append(relative)
        elif quoted in text or quoted_single in text:
            mention_hits.append(relative)
    if direct_hits:
        return "DIRECT", direct_hits[:3]
    if mention_hits:
        return "MENTION", mention_hits[:3]
    return "MISSING", []


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    root = Path(sys.argv[1])
    if not root.is_dir():
        print(f"[오류] 디렉터리가 없습니다: {root}", file=sys.stderr)
        return 2
    sources = load_lua_sources(root)
    print(f"[정보] lua 파일 {len(sources)}개 스캔")
    for name in sys.argv[2:]:
        status, hits = classify(name, sources, root)
        print(f"{status:8} {name:40} {', '.join(hits)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
