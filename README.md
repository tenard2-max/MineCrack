# ai_worldgen — Luanti 기반 AI 자동 3D 복셀 월드 생성 모드

개발 요건서: `DOC/[개발 요건서 v0.2] Luanti 기반 AI 자동 3D 복셀 월드 생성 모드 (ai_worldgen).md`

## 진행 상황

| 마일스톤 | 상태 |
| --- | --- |
| M0 환경 | 완료 (Luanti 5.18.0, VoxeLibre 0.93 소스, luacheck, Git, 노드명 검증) |
| M1 뼈대 | 완료 (`/ai_debug`, 폴백 로그, `with_voxelmanip`) |
| M2 기하 | 완료 코드/테스트 (`geometry.lua` 전 함수, `/test_geometry`). **인게임 육안 검증 대기** |
| M3 성곽 | 완료 코드/테스트 (`structures.castle`, `/spawn_castle`). **인게임 육안 검증 대기** (절차: `mods/ai_worldgen/tests/MANUAL_TEST_M3.md`) |
| M4 지면 보정/청크 경계 (+ 성문 진입로) | 완료 코드/테스트 (ground.lua, grid.lua, approach.lua, /spawn_castle 지면 보정과 진입로). **인게임 육안 검증 대기** (절차: mods/ai_worldgen/tests/MANUAL_TEST_M4.md) |
| M5~M7 | 예정 |

## 설치와 실행 (게임에서 직접 해 보기)

1. Luanti 설치: `winget install LuantiTeam.Luanti`
2. VoxeLibre 설치: Luanti 메인 메뉴 > 콘텐츠 > ContentDB 에서 VoxeLibre
3. `mods/ai_worldgen` 폴더를 월드의 `worldmods/` 폴더(또는 Luanti 의 `mods/` 폴더)에 복사
4. VoxeLibre 로 월드를 만들고 **서버 권한이 있는 상태(싱글플레이 포함)** 로 접속
5. 채팅창에서 `/test_geometry` 를 실행하면 기하 헬퍼 시연 장면이 앞쪽(+x, +z 방향)에 생긴다.
   왼쪽부터 순서대로: 상자, 속 빈 상자, 성가퀴, 탑과 나선 계단, 아치, 지붕, 구.
   마음에 안 들면 `/undo_last` 로 되돌린다.

### 명령어 (모두 `server` 권한)

| 명령어 | 동작 |
| --- | --- |
| `/ai_debug [on\|off]` | 디버그 로그 켜기/끄기, 노드 폴백 상태 확인 |
| `/test_geometry` | geometry 헬퍼 시연 (M2 육안 검증용) |
| `/clear_area <반경>` | 플레이어 중심 구 범위를 공기로 비움 (반경 상한 설정값, 기본 64) |
| `/undo_last` | 마지막 작업을 직전 상태로 복구 (1회분) |
| `/spawn_castle [n\|e\|s\|w]` | 플레이어 전방 20칸 앞에 40x40x25 성곽 생성. 인자는 성문이 향할 방향이고, 생략하면 성문이 플레이어를 향함. 크기와 높이는 설정 `castle_size`, `castle_height` |
| `/spawn_dungeon`, `/spawn_village` | 아직 미구현 (M6) |

**`/spawn_castle` 지면 보정 (M4)**: 성 자리 40 x 40 칸의 지면 높이를 샘플링해(나무, 잎, 눈, 풀꽃, 물, 용암은 지면이 아님) **중앙값 높이**를 마당 바닥으로 삼고, 낮은 쪽 칸은 조약돌 기초로 채우고 높은 쪽 땅은 성 안만 비웁니다. 지을 수 없으면 맵을 바꾸지 않고 사유를 알려 줍니다.

| 거부 사유 | 기준 (기본값) |
| --- | --- |
| 높이 편차 | 최고 - 최저 > `max_slope` (6) |
| 물 | 물속/물 위 지면 열 비율 > `max_water_ratio` (5%) |
| 용암 | 한 열이라도 있으면 거부 |
| 지반 없음, 탐색 범위 위쪽 끝, 이미 지은 구조물 위 | 탐색 범위 = 발 높이 +-(`max_slope` + 10) |
| 읽을 수 없는 구역 | 아직 생성되지 않은 지형 |
| 기초가 너무 깊음 | 기초 깊이 > `max_slope` + 2 |

설정: `castle_ground_adjust`(끄면 M3처럼 발 높이를 바닥으로 가정), `ground_reference`(median/min), `max_slope`, `max_water_ratio`, `castle_gate_approach`, `approach_max_length`.
**성문 진입로 (ORD-016)**: 성문 앞 땅과 마당 바닥의 단차가 2 이상이면 성문 바깥에 너비 7칸의 45도 계단(석재 벽돌 계단)을 자동으로 만들어 걸어 들어갈 수 있게 합니다(땅이 낮으면 내리막 홈, 높으면 오르막 홈). 길이는 단차와 같고 상한(`approach_max_length`, 기본 16)을 넘으면 사유와 함께 성 전체를 거부합니다. 진입로도 `/undo_last` 백업, 보호 구역 검사, 영역 상한에 포함됩니다. 기준본 성곽에만 적용되며 `/spawn_castle_qwen` 에는 적용하지 않습니다.
**한계:** 성문 바깥 진입로 외의 성벽 바깥은 정리하지 않습니다.
성곽 구성: 외벽, 코너 망루 4개, 성문, 3층 성채와 내부 나선 계단, 창, 횃불, 성가퀴. 네 방향은 하나의 좌표 변환(`transform.lua`)으로 만듭니다.
### 실행 배치 파일 (프로젝트 폴더에서 두 번 클릭)

| 파일 | 하는 일 |
| --- | --- |
| `install_mods.bat` | 모드, 게임, 텍스처 팩(Polygonia), 셰이더 설정, 월드 2개를 Luanti 에 연결 (Luanti 종료 후 실행) |
| `start_game.bat` | Luanti 메인 메뉴 열기 (월드와 모드는 메뉴에서 고름) |
| `start_voxelibre.bat` | `Castle_VoxeLibre` 월드로 바로 들어가기 |
| `start_mtg.bat` | `Castle_MTG` 월드로 바로 들어가기 |

사용한 외부 자원의 라이선스와 상업/개인 이용 구분은 `DOCS/LICENSES.md`.

인게임 확인 절차는 `mods/ai_worldgen/tests/MANUAL_TEST_M3.md`(성곽), `MANUAL_TEST_M4.md`(지면 보정)에 있습니다.

**결정적 배치 격자 (M4, 아직 맵 생성에는 연결되지 않음)**: `grid.lua` 가 월드를 `region_size`(256) 구역으로 나누고, 구역마다 시드와 구역 좌표로 만든 난수로 성 유무(밀도 `castle_density`), 위치, 성문 방향을 정합니다. 어느 청크에서 물어도 결과가 같으며, 청크를 가로지르는 성은 조각으로 나눠 그려도 한 번에 그린 것과 같음을 테스트로 증명했습니다. 자동 배치(`mapgen.lua`)는 M5 입니다.

## 마인크래프트(Java) 세이브 변환기 (`converter/`)

마인크래프트 **자바판 1.2 이상**(Anvil `.mca`, 1.2~1.12 숫자 ID 세이브와 1.13~1.17 세이브 포함) 세이브를 VoxeLibre 용 **새 Luanti 월드**로 바꾸는 외부 파이썬 창 프로그램입니다. (모드가 아니라 Luanti 밖에서 따로 실행하며, 원본 세이브는 건드리지 않습니다.) Y 오프셋은 기본 '자동'으로, 1.18+ 세이브는 +2, 그 이전 세이브는 -62 를 써서 바닥 베드록이 VoxeLibre 바닥(-62)에 오게 합니다. 변환된 블록이 0개이면 빈 월드를 만들지 않고 이유를 알려 줍니다. 첫 접속과 사망 후 리스폰은 변환된 지면 위 '시작 위치'(보고서에 표시)에서 합니다. 시작 위치 기록이 없던 옛 변환 월드는 `python -m converter.fix_start "<월드 폴더>" --near X Z` 로 고칠 수 있습니다.

1. 처음 한 번: `python -m pip install -r converter/requirements.txt`
2. `converter_start.bat` 두 번 클릭 → 세이브 폴더 선택 → **사전 점검**(청크 수, 예상 시간/용량 확인) → **변환 시작**
3. Luanti 메인 메뉴의 월드 목록에서 만들어진 월드를 선택 (출력 폴더 기본값은 Luanti 의 `worlds`)

창 없이 쓰려면 `python -m converter --help`. 단위 테스트는 `python -m unittest discover -s converter/tests -t .`.
실제 세이브는 1.6 시절 맵(Empirepolis, 청크 15,968개)으로 변환과 헤드리스 서버 로드까지 확인했습니다. 1.18+ 실제 세이브와 인게임 화면은 아직 확인하지 않았습니다. 확인 절차와 알려진 한계는 `converter/MANUAL_TEST.md`, 설계 결정은 `DOCS/USER_ORDERS.md` 의 DEC-037~048, DEC-051~055 참고.

## 개발 명령어 (프로젝트 루트, PowerShell)

```powershell
# 단위 테스트 (순수 Lua, 엔진 불필요)
lua mods/ai_worldgen/tests/run.lua

# 정적 검사 (경고 0건이어야 함)
tools\bin\luacheck.exe .

# 헤드리스 서버 통합 테스트 (VoxeLibre 월드에서 명령어 경로를 끝까지 실행하고 서버 종료)
# 합성 지형(경사, 언덕, 구덩이, 호수, 숲, 용암 등)으로 지면 보정을 검증한다.
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_selftest.ps1
# 지면 보정을 끈(M3 평지) 모드 검증
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_selftest.ps1 -FlatMode

# 노드 이름 검증 (VoxeLibre 소스에서 register 흔적 확인)
python tools/verify_nodes.py third_party/VoxeLibre mcl_core:stone mcl_torches:torch_wall
```

개발 환경을 처음 만들 때:

```powershell
winget install LuantiTeam.Luanti; winget install DEVCOM.Lua
git clone --depth 1 https://github.com/VoxeLibre/VoxeLibre third_party/VoxeLibre
# luacheck.exe 를 https://github.com/lunarmodules/luacheck/releases 에서 받아 tools/bin/ 에 둔다
```

## Qwen4-Max 연계

`prompts/context_pack.md` 를 새 대화의 첫 메시지에 붙여넣고, `prompts/feature_request_template.md` 의 요청문을 이어 쓴다.
받은 코드는 Cursor 에서 적용한 뒤 위의 단위 테스트, luacheck, 셀프 테스트로 검증한다.

## 요건서와 다르게 구현한 부분 (실제 API 확인 결과)

| 요건서 | 실제 구현 | 이유 |
| --- | --- | --- |
| 명령어에서 `vm:calc_lighting()` 호출 (FR-7) | `vm:write_to_map(true)` 로 조명 자동 계산 | `lua_api.md` 5.18: `calc_lighting` 은 맵젠 VoxelManip 전용 |
| `register_on_generated` 시그니처가 5.9 이후 바뀜 (3.1) | 메인 환경은 `(minp, maxp, blockseed)` 그대로, 맵젠 환경만 `(vmanip, minp, maxp, blockseed)`. `compat.lua` 가 두 형태를 모두 흡수 | 문서 확인. 맵젠 환경 사용 여부는 M5 에서 결정 |
| 별칭 `door_wood` | `door_wood_bottom`, `door_wood_top` | 문은 아이템 이름과 설치 노드 이름이 다르고 아래/위 2칸 |
| 별칭 표의 횃불 1종 | `torch`(바닥), `torch_wall`(벽) | VoxeLibre 는 벽 횃불이 별도 노드 |
| `mod.conf` 의 `depends = mcl_core, ...` | 전부 `optional_depends` | 노드가 없어도 폴백으로 로드되어야 함 (FR-2 AC) |
| 모듈은 `require` | `init.lua` 가 `loadfile` 로 불러 `import` 함수를 주입 | Luanti 모드 샌드박스에서는 `require` 불가. 같은 파일이 단위 테스트에서는 `require` 로 동작 |
| 파일 구성(5장): 지면 보정과 청크 경계는 `placement.lua` 에 | `ground.lua`(지면 샘플링, 계획, 기초), `grid.lua`(결정적 배치 격자), `terrain.lua`(엔진 노드 분류 어댑터)로 분리. `placement.lua` 는 이들을 묶는 `level_site` 제공 | 순수 함수를 엔진 비의존으로 유지하고 파일을 500줄 이하로 유지 |
| 파일 구성(5장) | `log.lua`, `geometry_demo.lua`, `transform.lua`, `placement.lua` 추가 | 로그 도구, 시연 장면, 4방향 좌표 변환, 플레이어 앞 배치 계산을 분리해 파일을 500줄 이하로 유지 |
| `castle_size` 최소 16, `castle_height` 최소 12 | 최소 32, 최소 20 | 성채(16x16)와 3층 나선 계단, 망루가 겹치지 않고 들어가려면 이 이상 필요 (단위 테스트에서 32~128 x 20~64 전 조합 검증) |
| 성곽 알고리즘은 Qwen 에게 의뢰(QA-008) | 에이전트가 직접 작성 | 사용자 지시 "다음단계 진행해" 에 따라 진행 |

## 라이선스

GPLv3 (`mods/ai_worldgen/LICENSE`). 외부 자원은 `mods/ai_worldgen/CREDITS.md` 에 기록한다.
