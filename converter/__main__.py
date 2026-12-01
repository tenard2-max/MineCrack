"""`python -m converter` 실행 진입점.

인자가 없으면 창(GUI)을 열고, 인자가 있으면 명령줄 모드로 변환한다. (python -m converter --help)
"""

import multiprocessing
import sys


def main() -> int:
    if len(sys.argv) > 1:
        from .cli import run_cli
        return run_cli()
    from .gui import main as run_gui
    return run_gui()


if __name__ == "__main__":
    # Windows 의 병렬 변환(ProcessPoolExecutor, spawn 방식) 자식 프로세스가 이 모듈을 다시 불러와도
    # 창이 또 뜨지 않도록 __name__ 검사 안에서만 실행한다. (freeze_support 는 exe 로 묶을 때 대비)
    multiprocessing.freeze_support()
    sys.exit(main())
