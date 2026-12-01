# 개발 내역 인덱스 (DEV_HISTORY)

실제로 수행한 개발 작업을 **검색과 추적이 쉽도록 인덱스 형태**로 누적하는 문서다.
오더는 `USER_ORDERS.md`, 질문과 답변은 `QA_LOG.md`에 있으며, 이 문서는 `DEV-###`로 두 문서와 연결한다.

> 역할 구분
> - `USER_ORDERS.md`: 사용자 오더와 그 결과 요지 (기준 문서)
> - `QA_LOG.md`: 질문과 답변
> - `DEV_HISTORY.md` (이 문서): 작업 단위별 상세 개발 내역 인덱스

## 운영 규칙

1. 작업 단위(기능, 마일스톤 일부, 환경 변경, 문서 변경)를 끝낼 때마다 `DEV-###`를 추가한다 (번호 연속, 삭제 금지).
2. 각 항목에는 일시, 마일스톤, 관련 `ORD`/`QA`, 요건서 항목(FR/AC), 변경 파일, 검증 결과, 남은 이슈를 적는다.
3. 검증하지 못한 항목은 `미검증`으로 표시한다 (특히 인게임 육안 확인).
4. 항목을 추가하면 아래 인덱스 표와 `파일별 인덱스`를 함께 갱신하고, `USER_ORDERS.md`의 해당 오더 `개발 결과`에도 요지를 반영한다.
5. 진행 중인 작업은 상태를 `진행중`으로 두고, 끝나면 `완료`로 바꾼다.

## 개발 내역 인덱스

| ID | 일시 | 마일스톤 | 작업 | 상태 | 관련 오더 | 관련 QA |
| --- | --- | --- | --- | --- | --- | --- |
| DEV-001 | 2026-11-26 | 계획 | 요건서 v0.2 검토, 단계별 계획 수립, 범위 합의 | 완료 | ORD-001, 003, 005, 006 | QA-001, 003, 004, 005 |
| DEV-002 | 2026-11-26 | M0 | 개발 환경 확인 및 도구 설치 (Luanti 5.18.0, Lua 5.4.6) | 완료 (일부 잔여) | ORD-004 | QA-002, 006 |
| DEV-003 | 2026-11-26 | 관리 | 문서 관리 체계 수립 (`DOCS/USER_ORDERS.md`) | 완료 | ORD-007, 008 | - |
| DEV-004 | 2026-11-26 | 관리 | Q&A 로그, 개발 내역 인덱스 문서 생성 | 완료 | ORD-009, 010 | QA-007 |
| DEV-005 | 2026-11-26 | M0 | VoxeLibre 0.93 확보, 노드 별칭 20개 검증, Git/luacheck/LICENSE, 헤드리스 셀프테스트 환경, Qwen 프롬프트 팩 (커밋 `761db49`) | 완료 | ORD-001, 002, 003, 004, 006 | - |
| DEV-006 | 2026-11-26 | M1, M2 | 모드 뼈대(init, config, compat, nodes, log, commands), `geometry.lua` 9개 헬퍼, 단위 테스트 46건, `/test_geometry` (커밋 `f379010`) | 완료 (인게임 육안 미검증) | ORD-001, 003, 005, 006 | QA-008 |
| DEV-007 | 2026-11-26 | M3 | 성곽 `structures.castle`(기준본), 4방향 변환 `transform.lua`, 배치 계산 `placement.lua`, `/spawn_castle`, 단위 테스트 87건, 서버 통합 테스트 100건 | 완료 (인게임 육안 미검증) | ORD-001, 002, 011 | QA-008, QA-010 |
| DEV-008 | 2026-11-26 | M3 | Qwen4-Max 성곽 요청서 `prompts/qwen_M3_castle_request.md` 작성 (로컬 위치 + 내용, 수락 기준, 비교 방식) | 완료 | ORD-002, 012 | QA-008, QA-011 |
| DEV-009 | 2026-11-26 | M3 | Qwen 성곽 검토, 크래시 1줄 수정본 통합, `/spawn_castle_qwen`, 비교 도구 `compare_castles.lua` | 완료 (인게임 육안 미검증) | ORD-012, 013 | QA-011, QA-012 |
| DEV-010 | 2026-11-26 | M3 | 기본 성곽 구현 결정: 기준본 채택, Qwen 구현은 비교 기록으로 보관. Qwen 연계 교훈 정리 | 완료 | ORD-014 | QA-012 |
| DEV-011 | 2026-11-26 | M4 | 지면 보정(`ground.lua`, `placement.level_site`, `terrain.lua`, `/spawn_castle` 지면 보정), 결정적 배치 격자 `grid.lua`, 청크 조각 합성 증명, 서버 합성 지형 시나리오 | 완료 (인게임 육안 미검증) | ORD-015 | QA-013, QA-014 |
| DEV-012 | 2026-11-26 | M4 보완 | 성문 진입로(`approach.lua`, `placement.level_site` 연동, 설정 `castle_gate_approach`, `approach_max_length`), 서버 BFS 도달성 시나리오 | 완료 (인게임 육안 미검증) | ORD-016 | QA-014 |
| DEV-013 | 2026-11-26 | 방향 전환 | 오픈소스 모드 10개와 의존 모드, Minetest Game 설치, 시작 시 고르는 월드 2개 (`tools/install_open_mods.ps1`). 새 모드 코드 없음 | 완료 (서버 로드 확인, 인게임 육안 미검증) | ORD-017, ORD-018 | QA-015 |
| DEV-014 | 2026-12-01 | 변환기 | 마인크래프트 자바판 세이브 -> Luanti(VoxeLibre) 새 월드 변환기 `converter/` (tkinter 창 + 명령줄, `converter_start.bat`). NBT/.mca 읽기, 블록 대응표, 맵블록 v28/v29 쓰기, 조명 계산, 테스트 135개, 헤드리스 Luanti 검증 | 완료 (**실제 자바판 세이브 미검증**) | ORD-026 | QA-017, QA-018 |
| DEV-015 | 2026-12-01 | 변환기 | 0노드 안전장치(항상 표본 점검, 0노드면 월드 삭제 + 이유/대처법) + 구버전 세이브 지원(1.2~1.12 숫자 ID, 1.13~1.17 옛 팔레트, 숫자 ID 표는 minecraft-data `legacy.json`) + Y 오프셋 자동(-62/+2). 테스트 185개 | 완료 (실제 1.6 맵 변환 + 헤드리스 로드 확인, 인게임 육안 미검증) | ORD-029 | QA-019 |
| DEV-016 | 2026-12-01 | 변환기 | 변환 월드 시작 위치 기록: 변환된 지면 위를 찾아 `players.sqlite`(singleplayer)와 `mod_storage.sqlite`(VoxeLibre 월드 스폰)에 기록(엔진 스키마 그대로), 보고서/GUI/CLI 안내, 기존 월드 보정 도구 `converter.fix_start`. 테스트 204개. Empirepolis 월드 보정 | 완료 (엔진 읽기/헤드리스 확인, **실제 착지는 사용자 인게임 확인 대기**) | ORD-030 | QA-020 |

## 상세 내역

### DEV-001 — 요건서 검토 및 계획 합의

- **마일스톤:** 계획
- **내용:**
  - `DOC/[개발 요건서 v0.2] ...md` 전체 검토. 접수 시점 워크스페이스에는 요건서 외 코드 없음.
  - 8단계(M0~M7) 계획과 기술 스택 예외(Lua) 설명 후 사용자 확인.
  - 확정: 1차 범위 M0~M2, 최소 버전 5.9, 개발 폴더 `mods/ai_worldgen`.
- **변경 파일:** 없음
- **검증:** 해당 없음

### DEV-002 — 개발 환경 확인 및 도구 설치

- **마일스톤:** M0
- **내용:**
  - 기존 도구 확인: Git 2.54.0, Python 3.14.5. Lua, luacheck, Luanti는 없었음.
  - winget으로 **Luanti 5.18.0**(`LuantiTeam.Luanti`), **Lua 5.4.6**(`DEVCOM.Lua`) 설치. 시스템 설치 승인 카드를 통해 진행.
  - 설치 직후 PATH에서 `lua -v`로 Lua 5.4.6 동작 확인.
- **잔여 작업:** Luanti 실행 파일/데이터 폴더 위치 확인, VoxeLibre 확보와 노드명 검증, `git init`, luacheck, `.luacheckrc`, 빈 모드 로드 확인 (DEV-005에서 진행)
- **변경 파일:** 시스템 설치 (프로젝트 파일 변경 없음)
- **검증:** Lua 실행 확인 완료. Luanti 실행과 모드 로드는 **미검증**

### DEV-003 — 문서 관리 체계 수립

- **마일스톤:** 관리
- **내용:** `DOCS/USER_ORDERS.md`를 오더와 개발 결과를 함께 보는 단일 기준 문서로 구성. 오더 ORD-001~008 소급 기록. 별도 `DEV_LOG.md`는 한때 존재했으나 ORD-008에 따라 통합 후 삭제.
- **변경 파일:** `DOCS/USER_ORDERS.md`
- **검증:** 파일 존재 확인

### DEV-004 — Q&A 로그와 개발 내역 인덱스 문서 생성

- **마일스톤:** 관리
- **내용:**
  - `DOCS/QA_LOG.md` 생성: 지금까지의 질문과 답변 QA-001~007 소급 기록.
  - `DOCS/DEV_HISTORY.md` 생성 (이 문서): DEV-001~005 인덱스.
  - `USER_ORDERS.md`에 ORD-009, ORD-010과 문서 간 연결 규칙 추가.
- **변경 파일:** `DOCS/QA_LOG.md`, `DOCS/DEV_HISTORY.md`, `DOCS/USER_ORDERS.md`
- **검증:** 파일 존재 확인

### DEV-005 — M0 개발 환경 구성 완료

- **마일스톤:** M0 / **작업 주체:** [ai_worldgen M0~M2 개발](c828cc03-40e8-45e5-9bba-0f5a7544c3f8) / **커밋:** `761db49`
- **내용:**
  - VoxeLibre 0.93 소스를 `third_party/`에 받음 (저장소에는 포함하지 않음).
  - 요건서 8장 별칭 표 노드 20개를 `register_node` 검색으로 검증 (`tools/verify_nodes.py`). 문(`door_wood_bottom`/`door_wood_top`)과 벽 횃불(`torch_wall`)은 별도 노드라 별칭을 분리.
  - `git init`, `.gitignore`, `.luacheckrc`, `luacheck.exe`(`tools/bin`), GPLv3 `LICENSE`, `CREDITS.md` 준비.
  - 헤드리스 셀프테스트 환경: `tools/run_selftest.ps1`, `tools/testmods/ai_worldgen_selftest` (서버 모드로 VoxeLibre 월드를 띄워 명령어 로직을 자동 점검).
  - Qwen4-Max 연계용 `prompts/context_pack.md`, `prompts/feature_request_template.md` (ORD-002 일부 이행).
- **변경 파일:** `.gitignore`, `.luacheckrc`, `README.md`, `tools/*`, `prompts/*`, `mods/ai_worldgen/LICENSE`, `mods/ai_worldgen/CREDITS.md`
- **검증:** 실제 서버에서 별칭 20개 모두 1순위 노드로 해석(폴백 0건). 모드 로드 에러 0건 확인.

### DEV-006 — M1 뼈대 + M2 기하 헬퍼 완료

- **마일스톤:** M1, M2 / **작업 주체:** [ai_worldgen M0~M2 개발](c828cc03-40e8-45e5-9bba-0f5a7544c3f8) / **커밋:** `f379010`
- **내용:**
  - M1: `mod.conf`, `init.lua`(모듈 주입 `import` 방식), `config.lua`, `compat.lua`, `nodes.lua`(폴백 체인, 누락 1회 로그), `log.lua`, `commands.lua`(`with_voxelmanip` 래퍼, `/ai_debug`, `/clear_area`, `/undo_last`, `/spawn_*` 안내 스텁), `settingtypes.txt`.
  - M2: `geometry.lua`에 `fill_box`, `fill_hollow_box`, `battlements`, `spiral_stair`, `carve_box`, `arch`, `cylinder_tower`, `pyramid_roof`, `in_area` + 추가 `fill_sphere`. `/test_geometry`와 `geometry_demo.lua`로 시연 구조물 생성.
  - 단위 테스트: `tests/` (compat, config, nodes, geometry, 공통 헬퍼, 러너).
- **요건서와 다르게 구현한 부분:**
  - `calc_lighting`은 맵젠 VoxelManip 전용이라 명령어에서는 `write_to_map(true)`로 조명 자동 계산.
  - `register_on_generated`는 메인 환경 `(minp, maxp, blockseed)`, 맵젠 환경 `(vmanip, ...)` — `compat.lua`가 두 형태 모두 수용.
  - `require` 대신 `init.lua`가 주입하는 `import` 사용 (모드 환경에서 `require` 불가).
- **변경 파일:** `mods/ai_worldgen/{mod.conf,init,config,compat,nodes,log,commands,geometry,geometry_demo}.lua`, `settingtypes.txt`, `mods/ai_worldgen/tests/*`
- **검증:**
  - 단위 테스트 46건 통과, `luacheck` 경고 0건.
  - 헤드리스 서버 통합 테스트 18건 통과 (실패 0): `/ai_debug`, `/test_geometry`(약 17ms), `/undo_last` 복구 일치, `/clear_area` 인자 검증, 시연 구조물 노드 확인.
  - **미검증:** 인게임 육안 확인, 나선 계단 보행 가능 여부 (단위 테스트는 인접성과 머리 위 공간까지만 확인).
- **남은 이슈:** `DOCS/` 폴더가 아직 Git에 커밋되지 않음. (DEV-007 커밋에 포함)

### DEV-007 — M3 성곽 (FR-4) 완료

- **마일스톤:** M3 / **작업 주체:** [ai_worldgen M0~M2 개발](c828cc03-40e8-45e5-9bba-0f5a7544c3f8) / **커밋:** `feat: M3 성곽 structures.castle와 /spawn_castle` (DOCS 포함)
- **오더/질문:** ORD-011 ("다음단계 진행해", 성곽은 에이전트 직접 작성), QA-008 해소, QA-010 신규
- **내용:**
  - `structures.lua`(신규): `castle(ctx, origin, opts)`. 버퍼 전용(vm, 플레이어 의존 없음), `{minp, maxp}`와 `details`(레이아웃, 계단 노드, 횃불, 문) 반환. 기본 40x40x25, `opts.size/height/facing`. 외벽(두께 3), 코너 망루 4개(반지름 4, 성가퀴, 창), 아치 성문(폭 5, 높이 7), 3층 성채(16x16, 층고 6), 내부 나선 계단(반지름 3, 지붕까지), 창, 횃불 24개, 성가퀴. 크기별 치수는 `castle_layout`에서 한 번에 계산. 부분 단계 함수(`build_ground`, `build_curtain_wall`, `build_gate`, `build_towers`, `build_keep_*`, `build_courtyard_torches`)로 분리.
  - `transform.lua`(신규): 방향 정규화(n/north/북 등), 시계 방향 90도 회전 횟수 `turns`, `rotate_cell`/`rotate_dir`/`rotate_angle`, `facedir`/`wallmounted` 회전. 4방향을 청사진 하나로 처리 (DEC-010).
  - `placement.lua`(신규, 순수 함수): `cardinal_from_yaw`, `footprint_ahead`(가장 가까운 변이 전방 20칸), `gate_facing_toward_player` (DEC-011). M4에서 지면 보정을 여기에 추가.
  - `commands.lua`: `/spawn_castle [n|e|s|w]` 구현 (`with_voxelmanip` 사용, `/undo_last` 지원, 1초 초과 시 경고, 잘못된 인자는 사용법).
  - `geometry.lua`: `battlements` 양 끝 대칭 패턴, `cylinder_battlements` 추가 (DEC-014).
  - `config.lua`, `settingtypes.txt`: `castle_size` 최소 32, `castle_height` 최소 20 (DEC-009).
  - 테스트: `tests/test_structures.lua`(신규), `test_transform.lua`(신규), `test_placement.lua`(신규), `walk.lua`(신규, 걸어서 도달 가능성 BFS 검사기), `test_geometry.lua`/`helpers.lua`/`run.lua` 보강. 수동 확인 절차 `tests/MANUAL_TEST_M3.md`(신규).
  - 헤드리스 통합 테스트(`tools/testmods/ai_worldgen_selftest`): `/spawn_castle` 4방향과 기본값, 잘못된 인자, 시간 제한, `/undo_last` 복구, 횃불 부착(엔진 `wallmounted_to_dir`), 계단 방향(`facedir_to_dir`), 문 위/아래 노드, 범위 밖 비침범.
- **개발 중 발견하고 고친 결함 (보행 BFS 테스트가 잡음, DEC-013):**
  - 나선 계단의 점프에는 머리 위 3칸이 필요한데 층 바닥 구멍이 2칸 높이만 뚫려 있어 2층에서 막힘 → 구멍을 3칸 높이까지 확대.
  - 대각선으로 꺾이는 구간에서 모서리 칸이 바닥 판에 막혀 3층에서 막힘 → 아래 두 단은 상하좌우 이웃 칸까지 비움 (계단 노드와 벽은 보존).
- **요건서와 다르게 구현한 부분:** 크기 하한 상향(DEC-009), 평지 가정(DEC-012), 배치 규칙(DEC-011), 성곽을 Qwen이 아닌 에이전트가 작성 (QA-008).
- **변경 파일:** `mods/ai_worldgen/{structures,transform,placement}.lua`(신규), `geometry.lua`, `commands.lua`, `config.lua`, `settingtypes.txt`, `mods/ai_worldgen/tests/{test_structures,test_transform,test_placement,walk}.lua`(신규), `tests/MANUAL_TEST_M3.md`(신규), `tests/{helpers,run,test_geometry}.lua`, `tools/testmods/ai_worldgen_selftest/init.lua`, `README.md`, `DOCS/*`
- **검증:**
  - 단위 테스트 **87건 통과**(M3 추가 41건: 변환/배치/성곽), `luacheck` **경고 0건**(22개 파일), 모든 파일 500줄 이하(최장 `structures.lua` 약 420줄).
  - 헤드리스 서버 통합 테스트 **100건 통과**(실패 0). 성곽 생성 약 20~33ms(한도 1초). 모든 방향에서 횃불 24개가 벽에 접하고 계단이 성채 쪽으로 오름을 엔진 함수로 확인.
  - 걸어서 지붕까지 오르기: 4방향 x 기본 크기, 그리고 최소(32x20)/홀수/대형(64x45) 크기에서 BFS로 검증. 계단 제거, 성문 막기 음성 대조군 통과.
  - **미검증:** 인게임 육안 확인(모양, 횃불 조명, 문 개폐, 취향), 지면이 평지가 아닌 곳 (M4), Luanti 5.9 실기.
- **후속 정정:** 이 구현은 작업 도중 사용자의 ORD-012(성곽은 Qwen에 요청)로 방식이 바뀌어 **비교용 기준본**이 되었다. 요청서 `prompts/qwen_M3_castle_request.md`는 ORD-012의 정식 산출물이며 DEV-008에서 관리한다.

### DEV-008 — Qwen4-Max 성곽 요청서 작성

- **마일스톤:** M3 (방식 변경) / **관련:** ORD-012, ORD-002, QA-008, QA-011
- **내용:**
  - 사용자 지시에 따라 성곽을 Qwen4-Max에 요청하기 위한 자급자족형 요청서 `prompts/qwen_M3_castle_request.md`를 작성. Qwen은 로컬 파일을 볼 수 없으므로 필요한 위치와 내용을 문서에 모두 담음.
  - 구성: (1) 사용 방법 (2) 로컬 위치 표 (3) 붙여넣기용 프롬프트: 규칙, 환경, `ctx`, 노드 별칭, `geometry` API, `transform` API, 좌표 규약, 성곽 사양 12항목, 수락 기준 A1~A7, 응답 형식 (4) 기준본과의 비교 방식 (5) 적용 절차 (6) 오류 환류 프롬프트 (7) 알려진 불확실성.
  - 좌표 규약은 기존 구현과 일치시킴: `origin` = 발자국 최소 모서리(x, z), `origin.y` = 플레이어 발 높이, 성문은 표준 방향에서 남쪽(-z), 회전은 `transform.rotate_cell`.
  - 에이전트 기준본(`structures.lua`)은 Qwen에게 보여주지 않도록 문서에 명시 (독립 비교).
- **변경 파일:** `prompts/qwen_M3_castle_request.md` (신규)
- **검증:** 문서 내용의 `geometry`/`transform` 시그니처와 좌표 규약을 당시 코드와 대조. Qwen 응답이 없어 요청서의 실효성은 **미검증**.
- **결과:** 사용자가 Qwen 응답을 `prompts/Qwen_lua_20261126_utm8x56zv.lua`로 등록 (QA-011). 검토는 DEV-009.

### DEV-009 — Qwen 성곽 검토와 두 구현 비교

- **마일스톤:** M3 / **관련:** ORD-013, ORD-012, QA-011, QA-012, DEC-016~018
- **내용:**
  - Qwen 파일을 코드 검토 후 `mods/ai_worldgen/castle_qwen.lua`로 복사 (원본과 해시 일치 확인), 원본은 `prompts/`에 수정 없이 보관.
  - 비교 도구 `tests/compare_castles.lua` 작성: 요청서의 수락 기준 A1~A7과 눈에 보이는 요소 B1~B2, 유리창 수, 노드 수, 시간을 3개 변형(기준본, Qwen 원본, Qwen 크래시 1줄 수정)에 같은 방식으로 적용. Qwen이 크래시해도 끝까지 비교하도록 정보 수집을 `pcall`로 보호.
  - 비교 도구 자체의 거짓 양성을 발견해 수정: B1(성가퀴 톱니) 검사 범위에 망루가 섞여 Qwen이 잘못 통과했음. 양 끝 10칸 제외로 수정 후 재실행.
  - **발견 1 (치명):** Qwen 원본은 항상 에러. `geometry.arch(ctx, wbox(...), arch_axis, air)`에서 다중 반환값이 인자 중간에서 첫 값만 남아 `arch`가 잘못된 인자를 받음. → 해당 호출을 `local gate_p1, gate_p2 = wbox(...)`로 분리하는 1줄 수정만 적용 (DEC-016).
  - **발견 2 (수정 후에도 남음):** 망루가 발자국 밖으로 튀어나옴(1840칸), 성채 출입구가 벽 2칸 중 1칸만 뚫려 성채 진입 불가(직접 확인: `lz=12` 문, `lz=13` 벽), 성가퀴 톱니 없음, 성문이 네모 구멍. 상세는 `USER_ORDERS.md` ORD-013.
  - `commands.lua`: 성곽 명령어를 공장 함수 `make_spawn_castle_command`로 일반화하고 `/spawn_castle_qwen` 추가 (DEC-017).
  - 헤드리스 서버 테스트에 `/spawn_castle_qwen` 검증 추가. 첫 시도에서 검사 위치가 Qwen 망루 안이라 1건 실패 → 위치 수정 후 통과. (코드 문제가 아닌 테스트 위치 문제)
  - `.luacheckrc`: `prompts/**` 제외, `castle_qwen.lua`는 스타일 경고만 제외 (DEC-018).
- **변경 파일:** `mods/ai_worldgen/castle_qwen.lua`(신규), `mods/ai_worldgen/tests/compare_castles.lua`(신규), `mods/ai_worldgen/commands.lua`, `tools/testmods/ai_worldgen_selftest/init.lua`, `.luacheckrc`, `DOCS/*`
- **검증:** 단위 테스트 87건 통과, 서버 통합 테스트 106건 통과(실패 0), `luacheck` 경고 0건. 비교 결과는 순수 Lua 환경 기준이며 **인게임 육안 확인은 미검증**.
- **남은 이슈:** 사용자가 기본 구현을 선택해야 함 (QA-012). Qwen 채택 시 결함 5건을 환류 프롬프트로 수정 요청 후 재비교.

### DEV-010 — 기준본 채택과 Qwen 연계 교훈

- **마일스톤:** M3 마무리 / **관련:** ORD-014, QA-012, DEC-019
- **내용:**
  - 사용자 선택("1로 가자")에 따라 기본 성곽을 기준본(`structures.castle`)으로 확정. 코드 변경 없음 (문서만).
  - Qwen 파일과 `/spawn_castle_qwen`은 비교 기록으로 보관. 실서비스 모드에 결함 있는 명령어가 남아 있으므로 M7에서 삭제 또는 `archive/` 이동을 결정한다.
  - **Qwen 연계에서 얻은 교훈 (다음 요청서에 반영):**
    1. Qwen 코드는 기능 요건은 비교적 잘 따르지만, Lua 언어 함정(다중 반환값이 인자 중간에서 잘림)과 공간 기하(망루 반지름과 중심 위치, 벽 두께 대비 출입구)에서 실수가 잦다.
    2. 요청서에 "`geometry` 함수 인자 중간에 다중 반환 함수를 쓰지 말고 지역 변수에 먼저 받을 것"과 "벽 두께만큼 출입구를 관통시킬 것" 같은 흔한 실수 항목을 체크리스트로 넣는다.
    3. 응답을 받으면 반드시 같은 수락 기준 테스트(`compare_castles.lua` 방식)를 먼저 돌려 결과를 Qwen에게 환류한다. 테스트 하네스를 요청서와 함께 제공하는 방안도 검토한다.
    4. 복잡한 3D 블루프린트(성곽)는 에이전트 구현이 더 안정적이었다. Qwen은 던전 그래프 같은 알고리즘 설계처럼 코드 양이 적고 검증이 쉬운 작업에 먼저 쓰는 편이 효율적일 수 있다. (판단은 사용자 몫)
- **변경 파일:** `DOCS/*`
- **검증:** 해당 없음 (문서 변경)

### DEV-011 — M4 지면 보정(FR-5)과 청크 경계(FR-6)

- **마일스톤:** M4 / **작업 주체:** [ai_worldgen M0~M2 개발](c828cc03-40e8-45e5-9bba-0f5a7544c3f8) / **커밋:** `feat: M4 지면 보정과 결정적 배치 격자` (DOCS 포함)
- **오더/질문:** ORD-015 ("진행해"), QA-013, QA-014 신규 / DEC-020~027
- **내용:**
  - `ground.lua`(신규, 순수): `make_classifier`(지면/물/용암/ignore 분류), `survey`(발자국 열마다 위에서 아래로 첫 지면, 상태 ok/ignored/not_found/above_range), `median`, `plan_site`(거부 사유 7종 + 계획), `apply_foundation`(마당 바닥 판 아래 빈 칸을 지면 노드를 남기고 채움).
  - `placement.lua`: `ground_search_range`, `survey_bounds`(VoxelManip 읽기 범위, 성 높이와 `max_slope` 여유 포함), `level_site`(survey -> plan -> 기초 적용, `{origin, plan, ...}` 또는 `nil, 사유`). 기존 `cardinal_from_yaw`, `footprint_ahead`, `gate_facing_toward_player`는 그대로.
  - `terrain.lua`(신규, 엔진 어댑터): `core.registered_nodes`에서 그룹으로 지면/액체 노드를 확장하고 `CONTENT_IGNORE`를 얹은 분류기를 한 번만 만들어 캐시.
  - `grid.lua`(신규, 순수): `region_of`, `region_seed`, `min_region_size`, `plan_region`, `castles_overlapping`, `footprint_overlaps`, `region_bounds`. 규칙과 M5 위험/해결안을 주석에 문서화 (DEC-025, DEC-026).
  - `commands.lua`: `with_voxelmanip`이 빌드 함수의 `nil, 사유` 반환을 거부로 처리 (DEC-024). `make_spawn_castle_command`가 `castle_ground_adjust` 설정에 따라 지면 보정 또는 M3 평지 모드로 동작하고 메시지에 지면 y, 편차, 기초 노드 수를 표시. `/spawn_castle_qwen`도 같은 공장 함수를 공유.
  - `config.lua`, `settingtypes.txt`: `castle_ground_adjust`(bool, 기본 켜짐), `ground_reference`(enum median/min, 잘못된 값은 경고 후 기본값), `max_water_ratio`(0~1, 기본 0.05). `max_slope`, `region_size`, `castle_density` 설명 갱신.
  - 테스트: `test_ground.lua`(지면 샘플링, 계획, 경사 등 합성 지형에서 공중 부양/매몰/걸어서 도달 BFS, 음성 대조군 3종), `test_grid.lua`(결정성, 구역 안 배치, 밀도, 청크 조회 == 전수 검사), `test_chunk_seams.lua`(청크 경계에 걸친 조각 합성 == 한 번에 그리기, 4방향, 80칸 정렬 포함), `terrain_builder.lua`(합성 지형 도우미), `test_config.lua` 확장, `helpers.lua`에 결정적 난수 공장과 노드 id 확장.
  - 서버 통합 테스트(`tools/testmods/ai_worldgen_selftest`): `terrain_scenarios.lua`(신규)가 VoxelManip으로 합성 지형 10종을 만들어 `/spawn_castle` 성공/거부, 바닥 판 높이, 공중 부양 없음, 매몰 없음, `/undo_last` 정확 복구(영역 전체 비교), 1초 이내를 확인. 실제 `PcgRandom`으로 배치 격자의 결정성, 밀도, 청크 조회 일치를 확인. `run_selftest.ps1 -FlatMode`로 지면 보정 끔 모드 확인 (DEC-027).
- **개발 중 발견하고 고친 결함:**
  - `apply_foundation`이 처음에 `depth`칸을 채워 자연 지면 노드까지 덮어씀 -> `depth - 1`칸만 채우도록 수정.
  - 합성 지형 테스트의 기울기 지형이 실제로는 편차 6이라 거부 테스트가 틀림 -> 지형 함수를 편차 7로 수정.
  - 서버 테스트에서 성 위에 성을 다시 지으면 거부됨을 발견(조약돌이 지면으로 읽힘) -> 의도된 동작으로 결정하고(DEC-023) 거부 메시지에 "이미 지은 구조물 위" 안내 추가, 테스트는 성을 짓기 전에 평지를 복원 (DEC-027).
  - z 방향 경사에서 성문 바깥 땅이 마당 바닥과 3칸 차이 나면 성문 접근 BFS가 실패 -> 진입로 미구현의 한계로 문서화하고 해당 시나리오는 성문 접근을 검사하지 않음 (DEC-022, QA-014).
- **요건서와 다르게 구현한 부분:** 파일 분리(DEC-020), 지면 판정(DEC-021), 거부 기준 수치(DEC-023), 배치 격자 규칙(DEC-025). 요건서의 "중앙값 또는 최저값" 기준 높이는 설정으로 둘 다 지원(기본 중앙값).
- **변경 파일:** `mods/ai_worldgen/{ground,grid,terrain}.lua`(신규), `placement.lua`, `commands.lua`, `config.lua`, `settingtypes.txt`, `mods/ai_worldgen/tests/{test_ground,test_grid,test_chunk_seams,terrain_builder,MANUAL_TEST_M4}`(신규), `tests/{helpers,run,test_config}.lua`, `tools/testmods/ai_worldgen_selftest/{init.lua,terrain_scenarios.lua(신규)}`, `tools/run_selftest.ps1`, `README.md`, `DOCS/*`
- **검증:**
  - 단위 테스트 **145건 통과**(기존 87 + 신규 58), `luacheck` **경고 0건**(32개 파일), 모든 파일 500줄 이하. `compare_castles.lua`의 기준본 항목 전부 통과 유지.
  - 헤드리스 서버 통합 테스트 **171건 통과**(실패 0), `-FlatMode` **111건 통과**. 처리 시간 17~41ms(한도 1초). `ai_worldgen` 관련 경고/오류 로그 없음.
  - **미검증:** 인게임 육안 확인 (QA-013, `tests/MANUAL_TEST_M4.md`), 실제 자연 지형(v7 산악, 해안), Luanti 5.9 실기.
- **남은 이슈:** 성문 진입로 미구현 (QA-014). M5에서 구조물별 고정 기준 높이 필요 (DEC-026). `ground.lua`의 탐색 범위(±16) 밖의 높은 산이나 깊은 계곡은 거부됨.
### DEV-012 — M4 보완: 성문 진입로 (ORD-016 1단계)

- **마일스톤:** M4 보완 / **작업 주체:** [ai_worldgen M0~M2 개발](c828cc03-40e8-45e5-9bba-0f5a7544c3f8) / **커밋:** `feat: M4 보완 성문 진입로 자동 생성` (DOCS 포함)
- **오더/질문:** ORD-016, QA-014 답변 / DEC-028 ~ DEC-030
- **내용:**
  - `approach.lua`(신규, 순수): `gate_geometry`(성문 중심, 바깥 방향, 옆 방향, 진입로 반너비 계산), `lane_cell`, `lane_extent`, `plan`(길이와 방향 결정, 거부 사유), `apply`(조약돌 기초, 석재 벽돌 계단, 위 공간 비우기). 4방향 모두 성문 통로와 정렬됨을 테스트.
  - `ground.lua`: `scan_column` 공개. `placement.lua`: `survey_bounds`가 성문 쪽으로 읽기 범위 확장, `level_site`가 진입로를 계획한 뒤(쓰기 전) 기초와 함께 적용하고 `site.approach`, `site.approach_nodes` 반환.
  - `commands.lua`: `make_spawn_castle_command`의 `with_gate_approach`(기준본 true, Qwen false). 메시지에 `성문 진입로: 오르막|내리막 N칸 (단차 S)` 또는 `단차가 작아 불필요`.
  - `config.lua`, `settingtypes.txt`: `castle_gate_approach`(bool, 기본 켜짐), `approach_max_length`(int, 기본 16, 4~32).
  - 테스트: `test_approach.lua`(26건: 길이 계산, 거부 사유, 4방향 정렬, 경사와 계단식 지형에서의 BFS 도달성, 음성 대조군, 나무 제거, 쓰기 범위, 거부 시 맵 불변), `test_config.lua` 2건 추가. 서버: `engine_walk.lua`(엔진 노드를 읽는 BFS), `terrain_scenarios.lua` 14종(진입로 4종 추가, 성공 시나리오 전부에 성문 바깥 -> 마당 걷기 확인).
- **개발 중 발견하고 고친 결함:** 도착 행 기준을 단차 -3~0 으로 했더니 진입로 끝이 지면보다 최대 3칸 높아 땅에서 올라갈 수 없었음(BFS가 발견) -> 도착 단차를 -1~0(점프 1회)으로 바꾸고 길이 기대값을 수정.
- **요건서와 다르게 구현한 부분:** 요건서에 없는 기능(사용자 선택). DEC-028 ~ DEC-030.
- **변경 파일:** `mods/ai_worldgen/approach.lua`(신규), `ground.lua`, `placement.lua`, `commands.lua`, `config.lua`, `settingtypes.txt`, `tests/{test_approach(신규),run,test_config,MANUAL_TEST_M4}`, `tools/testmods/ai_worldgen_selftest/{engine_walk(신규),terrain_scenarios,init}.lua`, `README.md`, `DOCS/*`
- **검증:**
  - 단위 테스트 **173건 통과**(기존 145 + 신규 28), `luacheck` **경고 0건**(35개 파일), `compare_castles.lua` 기준본 전 항목 통과 유지.
  - 헤드리스 서버 통합 테스트 **210건 통과**(실패 0), `-FlatMode` **111건 통과**.
  - **미검증:** 인게임 육안 확인(실제 자연 지형, 계단 모양, 정말로 걸어 들어가기), Luanti 5.9 실기. 절차: `MANUAL_TEST_M4.md` 2-1.
- **남은 이슈:** 진입로 길이 상한(기본 16) 때문에 아주 가파른 지형 앞 성문은 거부됨(성문 방향 인자로 회피 가능). 진입로 바깥(옆 칸)의 나무와 지형은 정리하지 않음.

### DEV-013 — 오픈소스 모드 10개 설치와 시작 시 월드 선택 (ORD-017, ORD-018)

- **마일스톤:** 방향 전환 / **작업 주체:** 메인 에이전트 / **커밋:** `chore: 오픈소스 모드 설치 스크립트와 문서`
- **오더/질문:** ORD-017, ORD-018, QA-015 / DEC-031 ~ DEC-034
- **내용:**
  - ContentDB 에서 후보 10개(towns, mg_villages, exploration_catholic_church, nativevillages, ruined_structures, simple_ruins, more_structures, villages_mtg, basic_houses, castle)와 의존 모드를 내려받아 `third_party/extra_mods` 에 풀었다(Git 제외). 의존 모드: living_villages, mcl_decor, handle_schematics, FaceDeer 성 모드 12종(anvil, castle_*, crafting_bench, orbs_of_time, ropes), unifieddyes, people, mobs(TenPlus1), dungeon_loot_chests, lootchest_modpack, magic_materials. 게임 Minetest Game 은 GitHub 에서 `git clone --depth 1`.
  - `tools/install_open_mods.ps1`: 위 자료를 Luanti 사용자 폴더의 `games/`, `mods/` 에 정션으로 연결하고 월드 2개 생성. 새 모드 코드는 없다.
  - 월드: `Castle_VoxeLibre`(VoxeLibre + towns, living_villages, mcl_decor, handle_schematics, mg_villages, basic_houses, exploration_catholic_church, ai_worldgen), `Castle_MTG`(Minetest Game + 나머지 `default` 요구 모드 전부).
- **검증:** 헤드리스 서버로 두 월드를 각각 약 75초 구동해 Lua 오류 없이 `listening` 까지 도달함을 로그로 확인(deprecated 경고만 있음). **미검증:** 인게임에서 각 모드의 구조물이 실제로 생성되는지, 구조물끼리 겹치는지, 호환성 세부(노드 이름 차이).
- **한계:** 10개 중 5개 이상이 `default` 를 요구해 VoxeLibre 에서는 쓸 수 없어 월드를 2개로 분리. simple_ruins 는 AGPL, 미디어 라이선스 혼재(CREDITS.md). winget 으로 Luanti 를 업데이트하면 포터블 폴더가 바뀔 수 있어 스크립트를 다시 실행해야 한다.

### DEV-014 — 마인크래프트(Java) 세이브 -> Luanti 월드 변환기 (ORD-026)

- **마일스톤:** 변환기 / **작업 주체:** 메인 에이전트 / **커밋:** `feat(converter): NBT/mca 읽기`, `feat(converter): 블록 대응표`, `feat(converter): Luanti 맵블록 쓰기`, `feat(converter): GUI`, `docs: ORD-026` (push 하지 않음)
- **오더/질문:** ORD-026, QA-017, QA-018 / DEC-037 ~ DEC-048
- **내용:**
  - 읽기: `nbt.py`(자체 NBT), `anvil.py`(region 헤더, 압축 gzip/zlib, 1.18+ `sections[].block_states` 팔레트와 비트 언패킹, 구형 `Level` 형식과 `Status != full` 구분).
  - 변환: `blockmap.py` + `block_map.json`(명시 항목 + 가족 패턴 + 별칭 + 접미사 규칙, 방향 `param2` 처리기), `pipeline.py`(청크 열 -> 맵블록, z 뒤집기, y 오프셋, 병렬, 취소, 사전 점검 표본 추정, 보고서), `lighting.py`(햇빛 + 인공 빛).
  - 쓰기: `mapblock.py`(직렬화 v28 zlib / v29 zstd, 역직렬화), `worldwriter.py`(`map.sqlite`, `world.mt`, `map_meta.txt`, 중복 폴더 이름 방지).
  - UI: `gui.py`(tkinter), `job.py`(스레드 + 메시지 큐), `summary.py`(요약 문장), `cli.py`, `__main__.py`, 루트 `converter_start.bat`, `README.md` 에 짧은 절.
  - 검증 도구: `verify/headless_verify.py` + 개발 전용 Lua 모드 `verify/lua_mods/mc_convert_verify` (임시 폴더 복사본에서만 사용, 게임플레이 기능 없음). VoxeLibre 등록 노드 2536개를 덤프해 대응표 대상 노드 1119개가 모두 실재함을 테스트로 확인.
- **검증:** 합성 `.mca`/`level.dat` 를 코드로 만들어 단위 테스트 135개 통과 (NBT, 비트 패킹, 팔레트 경계, 좌표 변환, 대응표, 맵블록 왕복, 월드 쓰기, 취소, 손상 청크, 병렬 결과 동일성, GUI 흐름, 명령줄(spawn 병렬)). 헤드리스 Luanti 5.18 + VoxeLibre 에서 변환 월드(v28, v29 각각)를 열어 노드 이름/`param2` 일치, 오류 로그 0건, 햇빛/동굴 어둠/횃불 빛 확인. **미검증:** 실제 자바판 세이브, 실제 Luanti 클라이언트 화면(빛과 방향 블록의 모양), `zstandard` 패키지 경로(이 PC 는 3.14 표준 zstd 사용).
- **발견/조치:** 실측으로 Luanti 가 `param1=0` 월드의 빛을 다시 계산해 주지 않음을 확인해 조명 계산을 추가(DEC-044). 변환 보고서 파일의 소요 시간이 두 번 계산되던 문제 수정. 취소는 작업 묶음(최대 32청크) 사이에서만 확인되어 작은 월드에서는 취소 반응이 느릴 수 있음.
- **한계:** 엔티티, 블록 엔티티, 바이옴 색, 계단 모서리, 문 열림, 연결형 블록 미변환. 방향 블록은 기본 규칙만. 대응표 1311개 중 정확 대응 857 + 의도적 공기 30, 규칙 근사 211, 대응 없음(돌 대체) 213. 네더/엔드 미변환. 1.18 미만 세이브 미지원. (-> DEV-015 에서 1.2~1.17 지원 추가)

### DEV-015 — 구버전 마크 세이브 지원 + 0노드 안전장치 (ORD-029)

- **마일스톤:** 변환기 / **작업 주체:** 메인 에이전트 / **커밋:** `168bb69 fix(converter): 0노드 변환 안전장치 ...`, `0df884b feat(converter): 1.18 미만(1.2~1.17) 세이브 지원 + Y 오프셋 자동 선택`, `docs: ORD-029 ...` (push 하지 않음)
- **오더/질문:** ORD-029, QA-019 / DEC-051 ~ DEC-055 (DEC-048 변경됨)
- **원인 분석:** 실제 맵의 사전 점검은 "표본이 모두 1.18 미만"으로 정상 거부. 그러나 GUI 는 점검 오류 뒤에도 '변환 시작'이 가능했고, `convert_world` 가 점검 결과 없이 `scan_world(sample_size=0)` 으로 대신해 거부 점검이 빠졌다. 0노드 결과를 막는 장치도 없어 빈 월드가 남았다.
- **내용:**
  - 안전장치(1차 커밋): `pipeline.convert_world` 가 표본 없는 점검이면 다시 점검, `_reject_unreadable_sample`, 0노드면 `writer.discard()` 후 `describe_empty_result()` 문구로 `ConversionError`. `job.py` 는 예상 못한 오류의 traceback 을 `detail` 로 분리, `gui.py` 는 오류 창에 전체 문구, `cli.py` 는 강조 배너.
  - 읽기: `anvil.py` 에 형식 판별(`detect_chunk_format`), 1.2~1.12 `Blocks/Add/Data` 해석(청크 열 단위, 문/큰 꽃 윗칸 보정), 1.13~1.17 `Palette/BlockStates`(DataVersion 2529 기준으로 넘나드는/넘지 않는 패킹, `unpack_spanning_palette_indices` numpy 벡터화), `Level.Status`/`TerrainPopulated` 처리. 1.18+ 경로는 변경 없음.
  - 숫자 ID 표: `build_legacy_blocks.py`(고정 커밋 URL + SHA-256 검사) -> `legacy_blocks.json`(1682개), `legacy_blocks.py`(`LegacyBlockTable`: 메타 대체, 모르는 ID -> `legacy:unknown_id_N`, 문 윗칸 키). `block_map.json` 에 `sign`/`wall_sign` 별칭 2줄.
  - Y 오프셋: `choose_y_offset`/`resolve_options`, `ScanResult.auto_y_offset(_reason)`, `ConversionReport.y_offset_auto`. GUI 콤보박스(`자동`/2/-62/직접 입력) + 안내 문구, CLI `--y-offset auto|정수`, `summary.describe_y_offset`.
  - 보고서: Y 오프셋과 선택 이유, 청크 형식별 개수, 장식 전 청크 수, 숫자 ID 표에 없는 블록(ID별 칸 수), 구버전 한계 문구. 청크 사유 이름 "1.18 미만" -> "미지원 형식".
- **검증:** 테스트 135 -> 142(안전장치) -> 185개 모두 통과(약 53초, 헤드리스 VoxeLibre 로드 4건 포함: 구버전 문 방향 월드 추가). 실제 맵 `Empirepolis 1.6. with miami` 를 `%TEMP%\conv_test` 로 CLI 변환: 청크 15,968개 전부 변환(1.2~1.12, 장식 전 518), 노드 199,037,861개, 맵블록 79,760개(41.1 MiB), 37.7초(작업자 4). 돌 대체 0, 표에 없는 ID 0, 규칙 근사(공기) 피스톤 665칸. 스폰 `/teleport 2046 75 2493`(기둥 암반 -62, 최상단 돌 73). 헤드리스 Luanti 5.18 로 임시 복사본을 열어 표본 33칸 일치, ERROR 0건 후 서버 종료(사용자의 실행 중인 Luanti 클라이언트는 건드리지 않음). 시험 월드/임시 파일 삭제. **미검증:** 인게임 화면, 1.13~1.17 및 1.18+ 실제 세이브(합성 세이브로만 확인).
- **한계:** 네더/엔드 미변환, 블록 엔티티 정보(침대 색/화분/머리/깃발/간판 글) 손실, 1.6 이하 모드가 쓴 174~255 번 ID 는 1.12 바닐라 블록으로 잘못 보일 수 있음, McRegion `.mcr` 미지원. 숫자 ID 표의 MIT 는 README 표기 기준(LICENSES 7-2 항목 14).

### DEV-016 — 변환 월드 시작 위치 기록과 기존 월드 보정 (ORD-030)

- **마일스톤:** 변환기 / **작업 주체:** 메인 에이전트 / **커밋:** `fix(converter): 변환 월드 시작 위치 기록 ...`, `docs: ORD-030 ...` (push 하지 않음)
- **오더/질문:** ORD-030, QA-020 / DEC-056 ~ DEC-058
- **원인 분석:** 사용자 월드의 `debug.txt` 로 확인 — 접속 9초 후 `died at (0,-314,1)`, 리스폰 `(-1, 0, -1)` 에서 재추락. `players.sqlite` 의 singleplayer 는 pos (-10,-5125,-10)(BS=10 -> 실제 y -512.5), hp 0. 변환 맵은 정상이며 시작 위치가 원점 허공인 것이 원인. VoxeLibre `mcl_spawn` 은 월드 스폰이 저장돼 있지 않으면 `static_spawnpoint` 또는 (0,8,0) 을 쓴다(`mcl_spawn/init.lua`).
- **내용:**
  - `startpoint.py`: 변환한 `map.sqlite` 를 읽기 전용으로 읽어 스폰 기둥의 맨 위 비공기 노드 + 1, 쓸 수 없으면 반경 8 근처, 그래도 없으면 변환 영역 중심 부근(마른 땅 우선). 맵블록 역직렬화는 기존 `mapblock.deserialize_mapblock` 재사용.
  - `playerdb.py`: 엔진이 만든 DB 의 CREATE 문을 그대로 쓴 `players.sqlite` 4개 테이블 + `mod_storage.sqlite` 의 `entries`. singleplayer 행(위치 x BS 10, hp 20, breath 10)과 `mcl_spawn_world_spawn_point` = `(x,y,z)`. 기존 파일은 건드리지 않음, 보정 모드는 `.bak` 백업 후 위치/체력/호흡만 갱신(UPSERT).
  - `pipeline.py`: 변환 끝에서 `flush` 후 `_record_start_position`, 보고서 `[시작 위치]` 절, `ConversionReport.start_position/start_files`. `gui.py` 완료 창과 `cli.py` 끝줄에 "시작 위치: (x, y, z) (첫 접속 시 자동으로 여기서 시작)", 기존 teleport 안내 유지.
  - `fix_start.py`: `python -m converter.fix_start <월드> [--near X Z] [--dry-run]`. Luanti 실행 중이면 거부, 이전/이후 값 출력.
  - 검증 도구: `verify/headless_verify.py` 에 `read_databases_via_engine`(엔진 `--migrate-players/--migrate-mod-storage files` 로 엔진이 읽은 값 확인, 엔진이 새로 만든 players.sqlite 스키마 얻기), 검증 모드에 `world_spawn` 확인 항목.
- **검증:** 테스트 185 -> 204개 모두 통과(새 19개, 약 105초). 수정한 월드를 임시 복사본에서 헤드리스 Luanti 5.18 + VoxeLibre 로 열어 ERROR 0건, 월드 스폰 (2046,74,2493), (2046,73,2493)=돌, 위 칸=공기. 엔진이 읽은 플레이어 position (20460,740,24930), hp 20, breath 10. 엔진이 새로 만든 players.sqlite 스키마와 우리 스키마 일치. 실제 월드: 백업 후 보정, `map.sqlite` 해시 불변. 시험 복사본/임시 폴더 삭제. **미검증:** 클라이언트 접속(실제 착지).
- **한계:** `on_newplayer` 콜백 미실행(기본 설정 영향 없음), `mcl_compass:recovery_pos` 는 옛 사망 위치(허공)로 남음, 스폰 기둥 맨 위가 나무/지붕이면 그 위에 섬.

## 파일별 인덱스 (변경 이력 역추적용)

| 파일 | 만들거나 수정한 작업 |
| --- | --- |
| `DOC/[개발 요건서 v0.2] ...md` | (사용자 제공, 수정 없음) |
| `DOCS/USER_ORDERS.md` | DEV-003, DEV-004 |
| `DOCS/QA_LOG.md` | DEV-004 |
| `DOCS/DEV_HISTORY.md` | DEV-004 |
| `DOC/커서 전달 오더.txt` | (사용자 제공 오더 원문, 수정 없음) |
| `.gitignore`, `.luacheckrc`, `README.md`, `LICENSE` | DEV-005 |
| `tools/*` (`verify_nodes.py`, `run_selftest.ps1`, `testmods/`, `bin/luacheck.exe`) | DEV-005 |
| `prompts/*` (`context_pack.md`, `feature_request_template.md`) | DEV-005 |
| `mods/ai_worldgen/mod.conf`, `init.lua`, `config.lua`, `compat.lua`, `nodes.lua`, `log.lua`, `commands.lua`, `settingtypes.txt` | DEV-006 |
| `mods/ai_worldgen/geometry.lua`, `geometry_demo.lua` | DEV-006 |
| `mods/ai_worldgen/tests/*` (compat, config, nodes, geometry, helpers, run) | DEV-006, 일부 DEV-007 수정 |
| `mods/ai_worldgen/structures.lua`, `transform.lua`, `placement.lua` | DEV-007 |
| `mods/ai_worldgen/tests/test_structures.lua`, `test_transform.lua`, `test_placement.lua`, `walk.lua`, `MANUAL_TEST_M3.md` | DEV-007 |
| `mods/ai_worldgen/geometry.lua`, `commands.lua`, `config.lua`, `settingtypes.txt` (M3 수정) | DEV-007 |
| `prompts/qwen_M3_castle_request.md` | DEV-008 |
| `mods/ai_worldgen/castle_qwen.lua` | DEV-009 (Qwen 원본 + 크래시 1줄 수정) |
| `prompts/Qwen_lua_20261126_utm8x56zv.lua` | (사용자 등록 Qwen 원본, 수정 없음) |
| `mods/ai_worldgen/tests/compare_castles.lua` | DEV-009 |
| `mods/ai_worldgen/commands.lua` (`/spawn_castle_qwen`) | DEV-009 |
| `.luacheckrc`, `tools/testmods/ai_worldgen_selftest/init.lua` (Qwen 항목) | DEV-009 |
| `tools/testmods/ai_worldgen_selftest/init.lua` (M3 검증 추가) | DEV-007 |
| `mods/ai_worldgen/LICENSE`, `CREDITS.md` | DEV-005 |
| `mods/ai_worldgen/ground.lua`, `grid.lua`, `terrain.lua` | DEV-011 |
| `mods/ai_worldgen/placement.lua`, `commands.lua`, `config.lua`, `settingtypes.txt` (M4 수정) | DEV-011 |
| `mods/ai_worldgen/tests/test_ground.lua`, `test_grid.lua`, `test_chunk_seams.lua`, `terrain_builder.lua`, `MANUAL_TEST_M4.md` | DEV-011 |
| `mods/ai_worldgen/tests/helpers.lua`, `run.lua`, `test_config.lua` (M4 수정) | DEV-011 |
| `tools/testmods/ai_worldgen_selftest/terrain_scenarios.lua`, `init.lua` (M4 시나리오), `tools/run_selftest.ps1` (`-FlatMode`) | DEV-011, 일부 DEV-012 수정 |
| `mods/ai_worldgen/approach.lua`, `tests/test_approach.lua`, `tools/testmods/ai_worldgen_selftest/engine_walk.lua` | DEV-012 |
| `mods/ai_worldgen/ground.lua`, `placement.lua`, `commands.lua`, `config.lua`, `settingtypes.txt`, `tests/test_config.lua`, `tests/MANUAL_TEST_M4.md` (진입로 수정) | DEV-012 |
| `converter/*.py`, `converter/block_map.json`, `converter/requirements.txt`, `converter/data/*`, `converter/verify/*`, `converter/tests/*`, `converter/MANUAL_TEST.md`, `converter/.gitignore` | DEV-014 |
| `converter_start.bat`, `README.md` (변환기 절) | DEV-014 |
| `DOCS/USER_ORDERS.md`, `QA_LOG.md`, `DEV_HISTORY.md`, `LICENSES.md` (5-1, 7-2 항목 12~13) | DEV-014 |
| `converter/legacy_blocks.py`, `converter/legacy_blocks.json`, `converter/build_legacy_blocks.py`, `converter/tests/test_legacy.py` | DEV-015 |
| `converter/anvil.py`, `pipeline.py`, `job.py`, `gui.py`, `cli.py`, `summary.py`, `block_map.json`, `tests/*`, `MANUAL_TEST.md` (구버전 지원, 0노드 안전장치) | DEV-015 |
| `README.md` (변환기 절), `DOCS/USER_ORDERS.md`, `QA_LOG.md`, `DEV_HISTORY.md`, `LICENSES.md` (5-1, 7-2 항목 14) | DEV-015 |
| `converter/startpoint.py`, `converter/playerdb.py`, `converter/fix_start.py`, `converter/tests/test_startpoint.py` | DEV-016 |
| `converter/pipeline.py`, `worldwriter.py`, `gui.py`, `cli.py`, `verify/headless_verify.py`, `verify/lua_mods/mc_convert_verify/init.lua`, `tests/test_headless.py`, `tests/test_gui_and_job.py`, `MANUAL_TEST.md` (시작 위치) | DEV-016 |
| `README.md` (변환기 절), `DOCS/USER_ORDERS.md`, `QA_LOG.md`, `DEV_HISTORY.md` | DEV-016 |

---

<!-- 새 작업은 인덱스 표, 상세 내역, 파일별 인덱스에 DEV-017부터 이어서 추가한다. -->
