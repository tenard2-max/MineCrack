# Qwen4-Max 요청서: M3 중세 성곽 블루프린트 (`castle_qwen.lua`)

이 문서 하나로 Qwen4-Max(chat.qwen.ai)에 성곽 코드를 요청할 수 있게 만든 **자급자족형 요청서**다.
Qwen은 내 PC의 파일을 볼 수 없으므로, 필요한 위치와 내용을 이 문서에 모두 담았다.

- 관련 오더: ORD-012 (성곽은 Qwen4-Max에 요청), ORD-002 (Qwen 연계)
- 관련 요건서: FR-4 (중세 성곽 블루프린트), 5.2 (공통 시그니처), 12.2 (프롬프트 템플릿)

## 1. 사용 방법 (사용자용)

1. chat.qwen.ai에서 **새 대화**를 열고 Qwen4-Max를 선택한다. 가능하면 Thinking 모드를 켠다.
2. **3장의 `[붙여넣기 시작]`부터 `[붙여넣기 끝]`까지**를 통째로 복사해 첫 메시지로 보낸다. (파일 첨부가 가능하면 2장의 "첨부 권장" 파일을 함께 올려도 된다.)
3. 응답에서 코드 블록 1개를 받아 `D:\Cursor\Qwen4Max\mods\ai_worldgen\castle_qwen.lua`로 저장한다.
4. Cursor에게 "castle_qwen.lua 적용하고 테스트해 줘"라고 요청한다. (적용 절차는 5장)
5. 오류가 나면 6장의 환류 프롬프트로 같은 대화에서 문제 함수만 수정 요청한다.
6. 대화가 길어지면 새 대화로 옮기고 3장부터 다시 시작한다. (요건서 4.4: 기능 1개당 새 대화)

## 2. 로컬 위치 (참고용, Qwen은 접근 불가)

프로젝트 루트: `D:\Cursor\Qwen4Max`

| 파일 (로컬 경로) | 역할 | Qwen에 필요한가 |
| --- | --- | --- |
| `mods\ai_worldgen\geometry.lua` | 순수 3D 기하 헬퍼 (완성). 성곽은 이것만 호출한다. | 3장에 공개 API 요약 포함. 첨부 권장 |
| `mods\ai_worldgen\transform.lua` | 회전 좌표/방향(param2) 변환 (완성). 회전은 이것만 쓴다. | 3장에 API 요약 포함. 첨부 권장 |
| `mods\ai_worldgen\nodes.lua` | 노드 별칭 -> content id (완성). 3장에 별칭 목록 포함. | 별칭 목록만 필요 |
| `mods\ai_worldgen\structures.lua` | 에이전트가 작성한 성곽 기준본. **Qwen에게 보여 주지 않는다** (독립 비교를 위해). | 불필요 |
| `mods\ai_worldgen\castle_qwen.lua` | **Qwen이 작성할 파일 (이번 요청의 산출물)** | 출력 대상 |
| `mods\ai_worldgen\tests\` | 단위 테스트 (`lua mods/ai_worldgen/tests/run.lua`) | 불필요 |
| `DOC\[개발 요건서 v0.2] ...md` | 요건서 (FR-4 근거) | 3장에 필요한 부분 반영 |
| `prompts\context_pack.md`, `prompts\feature_request_template.md` | 공용 컨텍스트 팩/템플릿 | 이 요청서에 통합됨 |

## 3. Qwen에게 붙여넣을 내용

`[붙여넣기 시작]` 아래부터 `[붙여넣기 끝]` 위까지를 복사한다. (바깥 코드 블록은 네 개의 백틱이므로, 안쪽 코드 블록째로 복사된다.)

[붙여넣기 시작]

````text
[시스템 성격]
당신은 Luanti 5.9~5.18 / VoxeLibre 모딩에 정통한 시니어 Lua 개발자입니다.
규칙:
(1) 생략(TODO, "..." 포함) 없는 완전한 코드
(2) core 네임스페이스만 사용 (minetest 금지). 단, 이번 파일은 core.* 도 호출하지 않는 순수 함수입니다.
(3) 전역 변수 금지, 지역 함수 사용, 주석은 한국어
(4) 존재가 확실하지 않은 노드/API는 사용하지 말고 목록으로 따로 알려줄 것
(5) math.random 대신 ctx.rng(PcgRandom)만 사용 (이번 성곽은 가능하면 난수 없이 결정적으로)
(6) 코드 뒤에 '검증이 필요한 가정' 목록을 짧게 덧붙일 것
(7) Lua 5.1(LuaJIT) 문법만: goto, 정수 나눗셈 //, 비트 연산자, math.round, table.unpack 사용 금지
(8) 파일 1개, 500줄 이하, 함수는 하나의 책임

[프로젝트]
Luanti + VoxeLibre 0.93 위에서, 사람이 검증한 3D 헬퍼 라이브러리(geometry)를 조합해 대규모 구조물을
버퍼에만 쓰는 순수 함수로 조립하는 모드(ai_worldgen)입니다. 당신은 헬퍼를 조합하는 "블루프린트 코드"만 작성합니다.
블록 좌표를 일일이 나열하지 말고 헬퍼를 조합하세요.

[환경]
- 모든 쓰기는 ctx 버퍼에만 합니다. VoxelManip, 플레이어, core.* 를 호출하지 않습니다.
- 모듈 로드 방식(파일 첫 줄에 그대로 쓰기):
    local import = type((...)) == "function" and (...) or require
    local geometry = import("geometry")
    local transform = import("transform")
  (require 직접 사용 금지. 단위 테스트에서는 require 로 동작합니다.)
- 파일은 마지막에 `return castle_module` 형태로 모듈 테이블을 반환합니다.

[1. 공통 컨텍스트 ctx]
ctx = { area = VoxelArea, data = table, param2 = table|nil, ids = { 별칭 -> content id }, rng = PcgRandom }
- 영역 밖 좌표는 geometry 가 조용히 무시합니다. (잘림 허용, 크래시 금지)
- 좌표는 {x=,y=,z=} 테이블. 소수는 반올림됩니다. p1/p2 순서가 뒤집혀도 됩니다.
- 방향이 필요한 노드는 geometry.fill_box(..., param2) 또는 geometry.set_voxel(..., param2) 로 기록합니다.
  param2 를 생략하면 0 으로 덮어씁니다.

[2. 노드 별칭: ids.<별칭> 만 사용]
air, stone, cobble, stonebrick, stonebrick_mossy, dirt, grass, sand, water, lava, planks, glass,
torch (바닥용), torch_wall (벽걸이, wallmounted param2), stair_stonebrick, slab_stonebrick,
door_wood_bottom, door_wood_top, chest, spawner
- 별칭에 없는 노드가 필요하면 지어내지 말고 "추가 필요 별칭" 으로 따로 요청하세요.

[3. geometry API (완성, 순수 함수, 반환값은 대부분 '기록한 노드 수')]
geometry.fill_box(ctx, p1, p2, node_id, param2?)
geometry.carve_box(ctx, p1, p2)                    -- 공기로 비움
geometry.fill_hollow_box(ctx, p1, p2, wall_id, floor_id?, ceil_id?)
    -- 겉면 wall_id, 최저 y 면 floor_id, 최고 y 면 ceil_id, 내부는 공기. 어느 축이든 길이 2 이하면 속까지 wall_id.
    -- ceil_id 에 ids.air 를 주면 뚜껑 없음.
geometry.battlements(ctx, p1, p2, node_id, step)
    -- p1,p2 의 x/z 테두리를 둘 중 높은 y 높이에 한 줄로 톱니 배치. 네 모서리는 항상 채움. 반환: 노드 수
geometry.cylinder_battlements(ctx, center, radius, y, node_id)  -- 원통 탑 꼭대기 체크무늬 톱니
geometry.spiral_stair(ctx, center, radius, y0, y1, step_id, pillar_id?, opts?)
    -- opts={start_angle(라디안), clockwise(bool)}. y 가 1 오를 때마다 블록 1개, 연속 계단은 8방향 인접.
    -- 반환: 노드 수, 계단 좌표 목록 {{x,y,z},...}
geometry.arch(ctx, p1, p2, axis("x"|"z"), node_id)
    -- axis 는 폭 방향, 다른 축은 벽 두께. 아래 직사각형 + 위 반원. node_id=ids.air 면 벽을 뚫는 통로.
geometry.cylinder_tower(ctx, center, radius, y0, y1, wall_id, opts?)
    -- opts={floor_id, roof_id, clear_inside=false 면 내부 안 비움}. radius>=2 면 속이 빔. 원 단면은 dx*dx+dz*dz <= r*r+r.
geometry.pyramid_roof(ctx, p1, p2, node_id)        -- 반환: 노드 수, 꼭대기 y (둘 중 낮은 y 부터 한 층씩 1칸 줄임)
geometry.fill_sphere(ctx, center, radius, node_id)
geometry.set_voxel(ctx, pos, node_id, param2?)
geometry.in_area(ctx, pos)
geometry.normalize_box(p1, p2) -> x1,y1,z1,x2,y2,z2

[4. transform API (완성). 회전 로직을 직접 새로 만들지 말고 반드시 이것을 쓸 것]
좌표계: x 는 동쪽(+), z 는 북쪽(+), y 는 위. 남쪽은 -z, 서쪽은 -x.
회전은 위에서 내려다본 시계 방향 90도 단위. turns: 남(S)=0, 서(W)=1, 북(N)=2, 동(E)=3.
transform.facing_to_turns(facing) -> turns|nil          -- "n","e","s","w"/north/북 등 허용
transform.normalize_facing(text) -> "n"|"e"|"s"|"w"|nil
transform.rotate_cell(lx, lz, size, turns) -> rx, rz     -- 정사각 발자국(한 변 size) 안 칸 (lx,lz)을 시계 방향 turns 번 회전. 칸은 0..size-1
transform.rotate_dir(dx, dz, turns) -> dx, dz            -- 수평 방향 벡터 회전 (x,z)->(z,-x)
transform.rotate_angle(angle, turns) -> angle            -- 각도(+x 에서 +z 쪽으로 증가) 회전
transform.rotate_facedir(facedir, turns) -> 0..3         -- facedir: 0=+z, 1=+x, 2=-z, 3=-x
transform.rotate_wallmounted(value, turns) -> value      -- wallmounted: 0=+y, 1=-y, 2=+x, 3=-x, 4=+z, 5=-z (벽이 있는 쪽을 가리킴)
transform.dir_to_facedir(dx, dz) -> 0..3
transform.dir_to_wallmounted(dx, dz) -> 2..5
- 블루프린트는 "표준 방향(성문이 남쪽 -z 을 바라봄)" 하나로만 작성하고, 그리기 직전에 로컬 좌표를
  transform.rotate_cell 로 월드 좌표로 바꾸는 "로컬 페인터" 함수 하나로 모든 회전을 처리하세요. (4벌 작성 금지)
- arch 의 axis 는 turns 가 홀수이면 "x" <-> "z" 를 바꿔야 합니다.
- spiral_stair 의 start_angle 은 transform.rotate_angle 로 돌리세요.

[5. 좌표 규약 (기준 구현과 반드시 일치)]
- castle(ctx, origin, opts) 의 origin 은 "성 발자국의 최소 모서리(x 최소, z 최소)"이고,
  origin.y 는 "플레이어 발이 있는 높이"입니다.
- 발자국은 origin.x .. origin.x+size-1, origin.z .. origin.z+size-1 의 정사각형입니다.
- 마당 바닥 판은 y = origin.y - 1, 성벽 같은 구조물은 y = origin.y 부터 올라갑니다. 최상단은 origin.y + height - 1 이하.
- 로컬 좌표 (lx, lz) 는 발자국 안 칸(0..size-1), 로컬 높이 ly 는 origin.y 가 0.
- 표준 방향에서 성문은 남쪽(-z) 변, 즉 lz 가 작은 쪽 벽 중앙입니다. 성문 축은 lx = floor(size/2).
- 회전은 발자국 중심 기준으로 transform.rotate_cell(lx, lz, size, turns) 를 사용합니다.
- 이번 단계(M3)에서는 지면 보정을 하지 않습니다: origin.y - 1 이 평평한 지면이라고 가정하고,
  발자국과 그 위 공간(y = origin.y .. origin.y+height-1)을 먼저 공기로 비운 뒤 짓습니다.
  (경사, 물/용암 회피는 이후 단계의 placement.lua 가 담당)

[요청: castle_qwen.lua]
파일 1개 `castle_qwen.lua` 를 작성하세요. 모듈 테이블을 반환하며 아래를 제공합니다.

  castle.castle(ctx, origin, opts) --> { minp = {x,y,z}, maxp = {x,y,z}, info = {...} }

opts:
- size   : 정수 32~128, 기본 40   (범위를 벗어나면 error 로 한국어 메시지)
- height : 정수 20~64, 기본 25    (범위를 벗어나면 error)
- facing : "n"|"e"|"s"|"w" (성문이 바라보는 방향), 기본 "s". transform.facing_to_turns 사용, 알 수 없으면 error

반환 minp/maxp 는 실제로 쓴 전체 범위(마당 바닥 판 y = origin.y-1 포함)입니다.
info 는 검증용 메타데이터입니다 (생략 금지):
  info.gate        = { x=, y=, z=, param2 = ... }              -- 월드 좌표의 성문 바닥 중앙 칸 (문이 있다면 문 위치)
  info.torches     = { {x=,y=,z=,param2=}, ... }               -- 놓은 벽걸이 횃불 전부 (월드 좌표, 실제 기록한 param2)
  info.stair_steps = { {x=,y=,z=}, ... }                        -- 중앙 성채 내부 나선 계단의 걸을 수 있는 칸 전부 (월드 좌표, 1층 바닥부터 3층 바닥까지 이어지는 순서)
  info.floors      = { y1, y2, y3 }                             -- 성채 1~3층의 걸을 수 있는 바닥 위 높이 (월드 y)
  info.layout      = { ... }                                   -- 사용한 치수표(자유 형식)

구성과 조건 (요건서 FR-4):
1. 규모 기본 40(가로) x 40(세로) x 25(높이). size, height 로 비례 조절. 모든 치수는 정수 함수로 계산하고 한 곳의 "치수표(layout)" 함수로 모읍니다.
2. 외벽(curtain wall): 발자국 테두리, 두께 3, 벽 몸체 높이는 height 의 약 40%(최소 8). 벽 위에 성가퀴(geometry.battlements).
3. 코너 망루 4개: 네 모서리에 geometry.cylinder_tower(반지름 4), 외벽보다 높게(height 의 약 80%), 꼭대기에 geometry.cylinder_battlements. 망루 내부는 비어 있어도 되지만 외벽 위 통로와 이어지게 하거나 최소한 모양이 어색하지 않게.
4. 성문: 남쪽(표준 방향) 벽 중앙에 폭 5, 높이 약 7 이하의 아치 통로(geometry.arch, node=ids.air)로 외벽을 관통해 마당과 바깥이 이어져야 합니다. 통로 바닥은 걸어 지나갈 수 있어야 합니다(막힘/단차 없음).
5. 중앙 성채(keep): 성문 축에 맞춰 중앙에 배치, 한 변 약 size*2/5(최대 32), 벽 두께 2, 지상 3층(층마다 바닥 판이 있고 한 층의 빈 공간 높이는 (height-5)/3 정도). 마당에서 성채로 들어가는 출입구(폭 3 이상, 문 노드 또는 개구부)가 성문 쪽 면에 있어야 합니다. 지붕 위에 성가퀴.
6. 내부 나선 계단: geometry.spiral_stair 로 성채 내부에서 1층 바닥부터 3층 바닥(또는 옥상)까지 이어지게. 각 층 바닥 판에는 계단이 올라갈 구멍(개구부)을 뚫어야 위층으로 이동할 수 있습니다. 계단 칸 머리 위 2칸은 비어 있어야 합니다.
7. 창문: 성채와 망루 벽에 유리(ids.glass) 창. 외벽에는 필요 없음.
8. 횃불: 성채 안과 마당 성문 주변 벽 안쪽 면에 벽걸이 횃불(ids.torch_wall)을 붙입니다.
   - param2 는 transform.dir_to_wallmounted(벽이 있는 쪽 방향 dx,dz) 로 계산하되, 로컬 방향을 transform.rotate_dir 로 먼저 돌린 뒤 변환합니다.
   - 횃불은 반드시 "단단한 벽 노드와 인접한 빈 칸"에 놓입니다. 공중에 뜨면 안 됩니다. info.torches 에 전부 기록.
9. 재료: ids.stonebrick(주), ids.cobble(기단/보조), ids.stonebrick_mossy(소량 장식), ids.planks(바닥/문틀), ids.glass(창), ids.slab_stonebrick(지붕선/장식). 필요하면 ids.stair_stonebrick 도 가능하지만 방향 규칙이 불확실하므로 사용을 최소화하고, 쓴다면 "가정" 목록에 방향 규칙을 명시하세요.
10. 난수는 쓰지 않아도 됩니다. 쓴다면 ctx.rng:next(a, b) 만 사용(이번 단계에서는 결정적 결과 권장: 같은 입력이면 같은 결과).
11. 영역(ctx.area) 밖으로 나가는 쓰기는 geometry 가 무시하므로, 별도 클리핑 코드를 만들 필요는 없지만 크래시가 나서는 안 됩니다.
12. 성능: 4방향 x 기본 크기에서 노드 수십만 개 이내, 루프 안에서 table/vector 생성 금지(헬퍼 호출은 OK).

수락 기준 (자동 테스트로 확인할 내용입니다. 코드가 이를 만족해야 합니다):
- A1. facing 4방향 모두 에러 없이 동작하고, 성문이 항상 facing 방향 벽 중앙에 있다 (info.gate 가 해당 변에 위치).
- A2. 같은 입력이면 같은 결과 (재현성).
- A3. 반환 minp/maxp 가 쓴 범위를 포함하고, origin.y-1 ~ origin.y+height-1, 발자국 범위를 벗어나지 않는다.
- A4. 성문 통로를 따라 바깥에서 마당까지 걸어서 도달 가능 (머리 위 2칸 공기, 바닥 단단함).
- A5. info.stair_steps 를 따라 1층에서 3층 바닥까지 연속 이동 가능 (인접 8방향, 높이 +1, 머리 위 공기 2칸).
- A6. info.torches 의 모든 횃불은 param2 가 가리키는 방향에 단단한 벽 노드가 있다.
- A7. size=32/40/64, height=20/25/40 조합에서 에러 없음.

응답 형식 (이 순서로, 군더더기 없이):
1) 설계 요약: 치수표(layout) 값과 각 부분의 좌표 범위를 표로 (짧게)
2) castle_qwen.lua 전체 코드 (코드 블록 1개, 생략 없이)
3) 검증이 필요한 가정 목록 (특히 param2 방향 규칙, 노드 별칭 사용 방식)
4) 추가 필요한 별칭이나 geometry 헬퍼가 있다면 시그니처만 제안 (구현 금지)
````

[붙여넣기 끝]

### 첨부 권장 파일 (파일 업로드가 되는 경우)

- `D:\Cursor\Qwen4Max\mods\ai_worldgen\geometry.lua`
- `D:\Cursor\Qwen4Max\mods\ai_worldgen\transform.lua`

첨부했다면 첫 메시지 마지막에 "첨부한 geometry.lua, transform.lua 가 3~4장의 실제 구현입니다. 불일치하면 첨부 파일이 우선합니다."를 덧붙인다.

## 4. 비교 방식 (같은 요건, 두 구현)

- 에이전트가 작성한 기준본: `mods\ai_worldgen\structures.lua` (`structures.castle`)
- Qwen4-Max 구현본: `mods\ai_worldgen\castle_qwen.lua` (`castle.castle`)
- 두 구현은 **같은 시그니처, 같은 좌표 규약, 같은 수락 기준(A1~A7)** 을 쓴다.
  단위 테스트를 두 구현에 같은 방식으로 돌려 통과 여부와 노드 수, 처리 시간을 비교한다.
- 어느 쪽을 `/spawn_castle` 기본값으로 쓸지는 비교 결과와 인게임 육안 확인 후 사용자가 정한다.

## 5. 받은 코드 적용 절차 (요건서 4.2)

1. 응답의 코드 블록을 `D:\Cursor\Qwen4Max\mods\ai_worldgen\castle_qwen.lua`로 저장한다.
2. `tools\bin\luacheck.exe mods\ai_worldgen` (경고 0건이어야 함)
3. `lua mods/ai_worldgen/tests/run.lua` (Qwen 구현본 수락 기준 A1~A7 테스트 포함 예정)
4. `powershell -File tools\run_selftest.ps1` (헤드리스 통합 테스트)
5. 인게임에서 성 내부를 걸어 3층까지 올라가 확인 후 커밋 (예: `feat: Qwen 성곽 castle_qwen`)

## 6. 오류 환류 프롬프트 (같은 대화에서)

```text
아래 함수에서 다음 오류가 발생했습니다. 원인을 설명하고 해당 함수만 수정해 주세요.
[에러 로그 발췌: debug.txt 의 ERROR/WARNING 줄, 또는 테스트 실패 메시지와 스택트레이스만]
[문제 함수 코드]
[기대 동작 / 실제 동작]
```

## 7. 알려진 불확실성 (사용자 확인 필요)

| 항목 | 내용 | 확인 방법 |
| --- | --- | --- |
| 벽걸이 횃불 방향 | wallmounted 값이 "벽이 있는 쪽"을 가리킨다는 규칙 (`core.dir_to_wallmounted` 규칙) | 인게임에서 횃불이 벽에 붙어 있는지 육안 확인 |
| 문 방향 | 문 노드의 facedir 해석 | 인게임에서 문이 열리는 방향 확인 |
| 계단 노드 방향 | stair facedir의 "오르는 방향" 해석 | Qwen이 계단 노드를 쓰면 가정 목록으로 받아 검증 |
| 5.9 호환 | 실행 검증은 5.18.0에서만 수행 | 필요 시 5.9 바이너리로 셀프테스트 |
