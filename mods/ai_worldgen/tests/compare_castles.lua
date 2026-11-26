-- tests/compare_castles.lua
-- 성곽 두 구현(에이전트 기준본 vs Qwen4-Max 구현본)을 같은 기준으로 비교하는 도구. (ORD-012)
-- 실행: 프로젝트 루트에서 `lua mods/ai_worldgen/tests/compare_castles.lua`
--
-- 이 파일은 `run.lua` 의 단위 테스트 묶음에 들어 있지 않다. (Qwen 구현이 실패해도 기본 테스트는 통과해야 하므로)
-- 비교 기준은 prompts/qwen_M3_castle_request.md 의 수락 기준 A1~A7 과, 눈으로 보이는 요소 몇 가지이다.
--   A1 4방향 동작, 성문이 요청한 방향 벽 중앙에만 뚫림
--   A2 같은 입력이면 같은 결과
--   A3 쓴 범위가 발자국과 선언한 minp/maxp 안
--   A4 성문 통로로 바깥에서 마당까지 걸어서 도달
--   A5 1~3층 바닥에 걸어서 도달 (나선 계단)
--   A6 횃불이 param2 가 가리키는 벽에 접함
--   A7 여러 크기/높이 조합에서 에러 없음
--   B1 외벽 성가퀴가 톱니 모양 / B2 성문이 아치(둥근 윗부분) / B3 유리창 수 / B4 처리 시간과 노드 수

local script_path = arg and arg[0] or "compare_castles.lua"
local tests_dir = script_path:match("^(.*)[/\\][^/\\]+$") or "."
local mod_dir = tests_dir .. "/.."
package.path = table.concat({ tests_dir .. "/?.lua", mod_dir .. "/?.lua", package.path }, ";")

local helpers = require("helpers")
local structures = require("structures")
local castle_qwen = require("castle_qwen")
local transform = require("transform")
local walk = require("walk")

local ids = helpers.ids
local get = helpers.get

local AREA_MIN = { x = 0, y = 0, z = 0 }
local AREA_MAX = { x = 89, y = 60, z = 89 }
local ORIGIN = { x = 12, y = 10, z = 12 }
local FACINGS = { "s", "w", "n", "e" }
local DEFAULT_SIZE, DEFAULT_HEIGHT = 40, 25

-- wallmounted 값 -> 벽이 있는 쪽 방향 (Luanti 규칙)
local WALL_DIRECTION = { [2] = { 1, 0 }, [3] = { -1, 0 }, [4] = { 0, 1 }, [5] = { 0, -1 } }

--------------------------------------------------------------------------------
-- 구현별 어댑터: 두 구현의 반환 형식을 공통 형식으로 맞춘다.
--   반환: { bounds, torches, floors, keep = {local_min, local_max}, stair_steps }
--------------------------------------------------------------------------------

-- Qwen 구현을 어댑터로 감싼다. castle_module: castle(ctx, origin, opts) 를 가진 모듈
local function qwen_adapter(castle_module)
    return function(ctx, origin, opts)
        local result = castle_module.castle(ctx, origin, opts)
        local layout = result.info.layout
        -- Qwen 의 info.layout 에는 성채 시작 칸이 없어서, 같은 공식(중앙 정렬)으로 계산한다.
        local keep_start = math.floor((layout.size - layout.keep_size) / 2)
        return {
            bounds = { minp = result.minp, maxp = result.maxp }, torches = result.info.torches,
            floors = result.info.floors, keep = { keep_start, keep_start + layout.keep_size - 1 },
            stair_steps = result.info.stair_steps,
        }
    end
end

-- Qwen 원본 파일(prompts/ 폴더, 수정 없음)을 모듈로 불러온다.
local function load_qwen_original()
    local chunk, load_error = loadfile(tests_dir .. "/../../../prompts/Qwen_lua_20261126_utm8x56zv.lua")
    if not chunk then
        error("Qwen 원본을 불러오지 못했습니다: " .. tostring(load_error))
    end
    return chunk(require)
end

local IMPLEMENTATIONS = {
    {
        name = "기준본(에이전트)",
        build = function(ctx, origin, opts)
            local bounds, details = structures.castle(ctx, origin, opts)
            local layout = details.layout
            local floors = {}
            for index, slab in ipairs(layout.slab_y) do
                floors[index] = origin.y + slab
            end
            return {
                bounds = bounds, torches = details.torches, floors = floors,
                keep = { layout.keep_start, layout.keep_end }, stair_steps = details.stair_steps,
            }
        end,
    },
    { name = "Qwen 원본(수정 없음)", build = qwen_adapter(load_qwen_original()) },
    { name = "Qwen 크래시 1줄 수정", build = qwen_adapter(castle_qwen) },
}

--------------------------------------------------------------------------------
-- 공통 도우미
--------------------------------------------------------------------------------

-- 지면(origin.y - 1)을 돌로 깐 빈 ctx
local function new_ground_ctx(area_max)
    local ctx = helpers.new_ctx(AREA_MIN, area_max or AREA_MAX)
    for x = AREA_MIN.x, ctx.area.MaxEdge.x do
        for z = AREA_MIN.z, ctx.area.MaxEdge.z do
            ctx.data[ctx.area:index(x, ORIGIN.y - 1, z)] = ids.stone
        end
    end
    return ctx
end

local function build(impl, facing, opts)
    local ctx = new_ground_ctx()
    local castle_opts = { facing = facing }
    for key, value in pairs(opts or {}) do
        castle_opts[key] = value
    end
    local result = impl.build(ctx, ORIGIN, castle_opts)
    return ctx, result
end

-- 로컬 칸 -> 월드 칸
local function to_world(local_x, local_z, size, turns)
    local rx, rz = transform.rotate_cell(local_x, local_z, size, turns)
    return ORIGIN.x + rx, ORIGIN.z + rz
end

local function is_air(ctx, x, y, z)
    return get(ctx, x, y, z) == ids.air
end

-- 성채 월드 발자국
local function keep_world_box(keep, size, turns)
    local ax, az = to_world(keep[1], keep[1], size, turns)
    local bx, bz = to_world(keep[2], keep[2], size, turns)
    return math.min(ax, bx), math.max(ax, bx), math.min(az, bz), math.max(az, bz)
end

local function reached(visited, x1, x2, z1, z2, feet_y)
    for _, cell in pairs(visited) do
        if cell.y == feet_y and cell.x >= x1 and cell.x <= x2 and cell.z >= z1 and cell.z <= z2 then
            return true
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- 검사 항목: 각 함수는 (통과 여부, 설명) 을 돌려준다.
--------------------------------------------------------------------------------

local checks = {}

function checks.A1_four_facings_and_gate_side(impl)
    local gate_cx = math.floor(DEFAULT_SIZE / 2)
    for _, facing in ipairs(FACINGS) do
        local ok, ctx, _ = pcall(build, impl, facing)
        if not ok then
            return false, "에러 (" .. facing .. "): " .. tostring(ctx)
        end
        local turns = transform.facing_to_turns(facing)
        -- 성문은 표준 방향 남쪽 벽 중앙을 회전한 위치. 폭 5 x 두께 3 이 y=origin.y+2 높이에서 뚫려야 한다.
        for dx = -2, 2 do
            for lz = 0, 2 do
                local x, z = to_world(gate_cx + dx, lz, DEFAULT_SIZE, turns)
                if not is_air(ctx, x, ORIGIN.y + 2, z) then
                    return false, string.format("성문 칸이 막혀 있음 (%s, local %d,%d)", facing, gate_cx + dx, lz)
                end
            end
        end
        -- 다른 세 벽의 중앙은 막혀 있어야 한다.
        for extra = 1, 3 do
            local x, z = to_world(gate_cx, 1, DEFAULT_SIZE, (turns + extra) % 4)
            if is_air(ctx, x, ORIGIN.y + 2, z) then
                return false, string.format("성문이 아닌 쪽 벽이 뚫려 있음 (성문 %s)", facing)
            end
        end
    end
    return true, "4방향 모두 성문이 요청한 방향 벽 중앙에만 있음"
end

function checks.A2_deterministic(impl)
    local ctx_a = build(impl, "e")
    local ctx_b = build(impl, "e")
    for i = 1, ctx_a.area.volume do
        if ctx_a.data[i] ~= ctx_b.data[i] or ctx_a.param2[i] ~= ctx_b.param2[i] then
            return false, "같은 입력인데 결과가 다름 (index " .. i .. ")"
        end
    end
    return true, "같은 입력이면 같은 결과"
end

function checks.A3_writes_inside_footprint_and_bounds(impl)
    local worst = nil
    for _, facing in ipairs(FACINGS) do
        local ctx = helpers.new_ctx(AREA_MIN, AREA_MAX)
        for i = 1, ctx.area.volume do
            ctx.data[i] = ids.stone -- 모든 쓰기가 값 변화로 드러나도록 돌로 채워 둔다
        end
        local result = impl.build(ctx, ORIGIN, { facing = facing })
        local minp, maxp = result.bounds.minp, result.bounds.maxp
        local out_of_footprint, out_of_bounds, changed = 0, 0, 0
        for x = AREA_MIN.x, AREA_MAX.x do
            for y = AREA_MIN.y, AREA_MAX.y do
                for z = AREA_MIN.z, AREA_MAX.z do
                    if get(ctx, x, y, z) ~= ids.stone then
                        changed = changed + 1
                        local in_footprint = x >= ORIGIN.x and x <= ORIGIN.x + DEFAULT_SIZE - 1
                            and z >= ORIGIN.z and z <= ORIGIN.z + DEFAULT_SIZE - 1
                            and y >= ORIGIN.y - 1 and y <= ORIGIN.y + DEFAULT_HEIGHT - 1
                        local in_bounds = x >= minp.x and x <= maxp.x and y >= minp.y and y <= maxp.y
                            and z >= minp.z and z <= maxp.z
                        if not in_footprint then out_of_footprint = out_of_footprint + 1 end
                        if not in_bounds then out_of_bounds = out_of_bounds + 1 end
                    end
                end
            end
        end
        if out_of_footprint > 0 or out_of_bounds > 0 then
            worst = worst or string.format("발자국 밖 %d칸, 선언한 범위 밖 %d칸 (성문 %s)",
                out_of_footprint, out_of_bounds, facing)
        end
        if changed < 5000 then
            return false, "성이 거의 그려지지 않음 (" .. changed .. "칸)"
        end
    end
    if worst then
        return false, worst
    end
    return true, "쓴 칸이 모두 발자국과 선언한 minp/maxp 안"
end

-- 성문 바깥(지면 위) 3칸 지점에서 출발해 걸어서 갈 수 있는 칸들
local function walk_from_outside(ctx, turns)
    local gate_cx = math.floor(DEFAULT_SIZE / 2)
    local sx, sz = to_world(gate_cx, -3, DEFAULT_SIZE, turns)
    return walk.reachable(ctx, { x = sx, y = ORIGIN.y, z = sz })
end

function checks.A4_walk_through_gate_to_courtyard(impl)
    local gate_cx = math.floor(DEFAULT_SIZE / 2)
    for _, facing in ipairs(FACINGS) do
        local ctx = build(impl, facing)
        local turns = transform.facing_to_turns(facing)
        local ok, visited = pcall(walk_from_outside, ctx, turns)
        if not ok then
            return false, "출발 지점 문제 (" .. facing .. "): " .. tostring(visited)
        end
        local cx, cz = to_world(gate_cx, 5, DEFAULT_SIZE, turns)
        local found = false
        for _, cell in pairs(visited) do
            if cell.x == cx and cell.z == cz then
                found = true
                break
            end
        end
        if not found then
            return false, "성문을 지나 마당(성문 안쪽 5칸)에 걸어서 도달하지 못함 (성문 " .. facing .. ")"
        end
    end
    return true, "4방향 모두 성문으로 들어가 마당에 도달"
end

function checks.A5_walk_to_all_three_floors(impl)
    for _, facing in ipairs(FACINGS) do
        local ctx, result = build(impl, facing)
        local turns = transform.facing_to_turns(facing)
        local ok, visited = pcall(walk_from_outside, ctx, turns)
        if not ok then
            return false, "출발 지점 문제 (" .. facing .. "): " .. tostring(visited)
        end
        local x1, x2, z1, z2 = keep_world_box(result.keep, DEFAULT_SIZE, turns)
        for index, floor_y in ipairs(result.floors) do
            if not reached(visited, x1, x2, z1, z2, floor_y + 1) then
                return false, string.format("%d층 바닥에 걸어서 도달하지 못함 (성문 %s, 최고 도달 %s)",
                    index, facing, walk.highest_reached(visited))
            end
        end
    end
    return true, "4방향 모두 3층 바닥까지 걸어서 도달"
end

function checks.A6_torches_attached_to_walls(impl)
    for _, facing in ipairs(FACINGS) do
        local ctx, result = build(impl, facing)
        if #result.torches < 1 then
            return false, "횃불이 없음"
        end
        for _, torch in ipairs(result.torches) do
            local where = string.format("(%d,%d,%d) 성문 %s", torch.x, torch.y, torch.z, facing)
            if get(ctx, torch.x, torch.y, torch.z) ~= ids.torch_wall then
                return false, "info.torches 위치에 횃불 노드가 없음 " .. where
            end
            local direction = WALL_DIRECTION[torch.param2]
            if not direction then
                return false, "수평 wallmounted 값이 아님 " .. where
            end
            local wall_id = get(ctx, torch.x + direction[1], torch.y, torch.z + direction[2])
            if wall_id == nil or walk.PASSABLE[wall_id] then
                return false, "횃불 뒤가 벽이 아님(공중에 뜸) " .. where
            end
        end
    end
    return true, "모든 횃불이 param2 방향의 단단한 벽에 접함"
end

function checks.A7_size_and_height_combinations(impl)
    local count = 0
    for _, size in ipairs({ 32, 40, 64 }) do
        for _, height in ipairs({ 20, 25, 40 }) do
            local ok, err = pcall(build, impl, "n", { size = size, height = height })
            if not ok then
                return false, string.format("size=%d height=%d 에러: %s", size, height, tostring(err))
            end
            count = count + 1
        end
    end
    return true, count .. "개 조합 모두 에러 없음"
end

-- 외벽 바깥면 위쪽이 톱니(높이가 둘 이상)인지 본다. (성문 s, 남쪽 벽의 바깥면 z = origin.z)
function checks.B1_battlements_are_crenellated(impl)
    local ctx = build(impl, "s")
    local heights = {}
    -- 코너 망루(반지름 4, 구현에 따라 x=0..8 까지 닿음)가 섞이지 않도록 양 끝 10칸은 제외한다.
    for x = ORIGIN.x + 10, ORIGIN.x + DEFAULT_SIZE - 11 do
        local top
        for y = ORIGIN.y + DEFAULT_HEIGHT - 1, ORIGIN.y, -1 do
            if not is_air(ctx, x, y, ORIGIN.z) then
                top = y
                break
            end
        end
        if top then
            heights[top] = true
        end
    end
    local distinct = 0
    for _ in pairs(heights) do
        distinct = distinct + 1
    end
    if distinct >= 2 then
        return true, "외벽 위가 블록과 틈으로 번갈아 보임"
    end
    return false, "외벽 위가 평평함 (성가퀴 톱니가 보이지 않음)"
end

-- 성문 안쪽(lz=1)에서, 가운데는 비었는데 가장자리는 막힌 높이가 있으면 둥근 윗부분이 있는 것
function checks.B2_gate_has_arched_top(impl)
    local ctx = build(impl, "s")
    local gate_cx = math.floor(DEFAULT_SIZE / 2)
    for y = ORIGIN.y, ORIGIN.y + DEFAULT_HEIGHT - 1 do
        local center_open = is_air(ctx, ORIGIN.x + gate_cx, y, ORIGIN.z + 1)
        local edge_blocked = not is_air(ctx, ORIGIN.x + gate_cx + 2, y, ORIGIN.z + 1)
        if center_open and edge_blocked and y > ORIGIN.y + 2 then
            return true, "성문 윗부분이 둥글게 보임"
        end
    end
    return false, "성문이 네모 구멍임 (아치 윗부분 없음)"
end

--------------------------------------------------------------------------------
-- 실행과 출력
--------------------------------------------------------------------------------

local CHECK_ORDER = {
    { "A1_four_facings_and_gate_side", "A1 4방향, 성문 위치" },
    { "A2_deterministic", "A2 재현성" },
    { "A3_writes_inside_footprint_and_bounds", "A3 쓴 범위" },
    { "A4_walk_through_gate_to_courtyard", "A4 성문 통과" },
    { "A5_walk_to_all_three_floors", "A5 3층까지 도달" },
    { "A6_torches_attached_to_walls", "A6 횃불 부착" },
    { "A7_size_and_height_combinations", "A7 크기/높이 조합" },
    { "B1_battlements_are_crenellated", "B1 성가퀴 톱니" },
    { "B2_gate_has_arched_top", "B2 아치 성문" },
}

local function count_changed_nodes(impl)
    local ctx = build(impl, "s")
    local total, glass = 0, 0
    for i = 1, ctx.area.volume do
        if ctx.data[i] ~= ids.air then
            total = total + 1
        end
        if ctx.data[i] == ids.glass then
            glass = glass + 1
        end
    end
    -- 지면 판(영역 전체 한 층)은 제외한다.
    local ground = (AREA_MAX.x - AREA_MIN.x + 1) * (AREA_MAX.z - AREA_MIN.z + 1)
    return total - ground, glass
end

local function measure_time_ms(impl)
    local best
    for _ = 1, 3 do
        local ctx = new_ground_ctx()
        local started = os.clock()
        impl.build(ctx, ORIGIN, { facing = "s" })
        local elapsed = (os.clock() - started) * 1000
        best = best and math.min(best, elapsed) or elapsed
    end
    return best
end

local summary = {}
for _, impl in ipairs(IMPLEMENTATIONS) do
    print(string.format("\n===== %s =====", impl.name))
    local row = { name = impl.name, results = {} }
    for _, entry in ipairs(CHECK_ORDER) do
        local ok, passed, message = pcall(checks[entry[1]], impl)
        if not ok then
            passed, message = false, "검사 중 에러: " .. tostring(passed)
        end
        row.results[#row.results + 1] = { label = entry[2], passed = passed, message = message }
        print(string.format("[%s] %s - %s", passed and "통과" or "실패", entry[2], message))
    end
    -- 구현이 크래시해도 비교가 끝까지 되도록 정보 수집도 pcall 로 감싼다.
    local info_ok, nodes_count, glass = pcall(count_changed_nodes, impl)
    if info_ok then
        row.nodes, row.glass, row.time = nodes_count, glass, measure_time_ms(impl)
        print(string.format("[정보] B3 유리창 노드 %d개, B4 노드 수 %d, 처리 시간 약 %.1f ms (순수 Lua 5.4)",
            row.glass, row.nodes, row.time))
    else
        row.nodes, row.glass, row.time = "-", "-", "-"
        print("[정보] B3/B4 측정 불가 (성이 만들어지지 않음)")
    end
    summary[#summary + 1] = row
end

print("\n===== 요약 =====")
local header = "| 항목 |"
local divider = "| --- |"
for _, row in ipairs(summary) do
    header = header .. " " .. row.name .. " |"
    divider = divider .. " --- |"
end
print(header)
print(divider)
for index, entry in ipairs(CHECK_ORDER) do
    local line = "| " .. entry[2] .. " |"
    for _, row in ipairs(summary) do
        line = line .. " " .. (row.results[index].passed and "통과" or "실패") .. " |"
    end
    print(line)
end
for _, field in ipairs({ { "유리창 노드", "glass" }, { "노드 수", "nodes" } }) do
    local line = "| " .. field[1] .. " |"
    for _, row in ipairs(summary) do
        line = line .. " " .. tostring(row[field[2]]) .. " |"
    end
    print(line)
end
