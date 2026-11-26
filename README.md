# ai_worldgen — Luanti 기반 AI 자동 3D 복셀 월드 생성 모드

개발 요건서: `DOC/[개발 요건서 v0.2] Luanti 기반 AI 자동 3D 복셀 월드 생성 모드 (ai_worldgen).md`

## 진행 상황

| 마일스톤 | 상태 |
| --- | --- |
| M0 환경 | 완료 (Luanti 5.18.0, VoxeLibre 0.93 소스, luacheck, Git, 노드명 검증) |
| M1 뼈대 | 완료 (`/ai_debug`, 폴백 로그, `with_voxelmanip`) |
| M2 기하 | 완료 코드/테스트 (`geometry.lua` 전 함수, `/test_geometry`). **인게임 육안 검증 대기** |
| M3 성곽 | 완료 코드/테스트 (`structures.castle`, `/spawn_castle`). **인게임 육안 검증 대기** (절차: `mods/ai_worldgen/tests/MANUAL_TEST_M3.md`) |
| M4~M7 | 예정 |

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

**`/spawn_castle` 의 한계 (M3)**: 플레이어 **발 높이를 바닥**으로 하는 평지를 가정합니다. 지면 보정은 M4 에서 구현합니다.
성곽 구성: 외벽, 코너 망루 4개, 성문, 3층 성채와 내부 나선 계단, 창, 횃불, 성가퀴. 네 방향은 하나의 좌표 변환(`transform.lua`)으로 만듭니다.
인게임 확인 절차는 `mods/ai_worldgen/tests/MANUAL_TEST_M3.md` 에 있습니다.

## 개발 명령어 (프로젝트 루트, PowerShell)

```powershell
# 단위 테스트 (순수 Lua, 엔진 불필요)
lua mods/ai_worldgen/tests/run.lua

# 정적 검사 (경고 0건이어야 함)
tools\bin\luacheck.exe .

# 헤드리스 서버 통합 테스트 (VoxeLibre 월드에서 명령어 경로를 끝까지 실행하고 서버 종료)
powershell -NoProfile -ExecutionPolicy Bypass -File tools\run_selftest.ps1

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
| 파일 구성(5장) | `log.lua`, `geometry_demo.lua`, `transform.lua`, `placement.lua` 추가 | 로그 도구, 시연 장면, 4방향 좌표 변환, 플레이어 앞 배치 계산을 분리해 파일을 500줄 이하로 유지 |
| `castle_size` 최소 16, `castle_height` 최소 12 | 최소 32, 최소 20 | 성채(16x16)와 3층 나선 계단, 망루가 겹치지 않고 들어가려면 이 이상 필요 (단위 테스트에서 32~128 x 20~64 전 조합 검증) |
| 성곽 알고리즘은 Qwen 에게 의뢰(QA-008) | 에이전트가 직접 작성 | 사용자 지시 "다음단계 진행해" 에 따라 진행 |

## 라이선스

GPLv3 (`mods/ai_worldgen/LICENSE`). 외부 자원은 `mods/ai_worldgen/CREDITS.md` 에 기록한다.
