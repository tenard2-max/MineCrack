-- ai_worldgen_selftest: M4 지면 보정 시나리오 (개발 전용)
-- 헤드리스 서버의 실제 맵에 합성 지형(경사/언덕/구덩이/호수/숲/용암 등)을 VoxelManip 으로 만든 뒤
-- /spawn_castle 이 올바르게 짓거나 거부하는지, /undo_last 가 정확히 복구하는지 확인한다.
-- init.lua 가 dofile 로 불러오며, env = { report, run_command, node_name_at, set_player_position } 를 받는다.

local scenarios = {}

local engine_walk = dofile(core.get_modpath(core.get_current_modname()) .. "/engine_walk.lua")

local SCENARIO_COLUMN_SPACING = 70           -- 시나리오 지형 사이 간격 (지형 폭 61)
local SCENARIO_FIRST_X = 160
local SCENARIO_ROW_Z = { 0, 80, 160 }             -- 플레이어 z (성 발자국은 z+20..z+59)
local PLAYER_Y = 100
local GROUND_TOP_Y = 99                      -- 평지 지면 높이
local TERRAIN_HALF_WIDTH = 30                -- 지형 만드는 폭: 플레이어 x +-30
local FOOTPRINT_SIZE = 40
local TIME_LIMIT_MS = 1000
local TERRAIN_Y_MIN = 80
local TERRAIN_Y_MAX = 135
local WALK_START_DISTANCE = 12              -- 성문 바깥 몇 칸에서 걸어 출발할지

--------------------------------------------------------------------------------
-- 합성 지형
--------------------------------------------------------------------------------

local function content_id(name)
    return core.get_content_id(name)
end

local function footprint_of(center_x, center_z)
    return center_x - 20, center_z + 20 -- min_x, min_z (yaw 0, 전방 20칸)
end

--- 지형을 만든다.
-- spec = { height_at(x, z) = 지면(또는 바닥) y, top = "mcl_core:dirt_with_grass" 등,
--          liquid_at(x, z) = nil | { name, top_y }, decorate(put) = 나무 등 }
local function build_region(minp, maxp, spec)
    local vm = core.get_voxel_manip(minp, maxp)
    local emin, emax = vm:get_emerged_area()
    local area = VoxelArea(emin, emax)
    local data = vm:get_data()

    local stone, dirt = content_id("mcl_core:stone"), content_id("mcl_core:dirt")
    local top = content_id(spec.top or "mcl_core:dirt_with_grass")
    local air = content_id("air")

    for z = minp.z, maxp.z do
        for x = minp.x, maxp.x do
            local height = spec.height_at(x, z)
            local liquid = spec.liquid_at and spec.liquid_at(x, z)
            local liquid_id = liquid and content_id(liquid.name)
            for y = emin.y, emax.y do
                local id = air
                if y == height then
                    id = top
                elseif y < height and y >= height - 3 then
                    id = dirt
                elseif y < height then
                    id = stone
                elseif liquid and y <= liquid.top_y then
                    id = liquid_id
                end
                data[area:index(x, y, z)] = id
            end
        end
    end

    if spec.decorate then
        spec.decorate(function(x, y, z, name)
            data[area:index(x, y, z)] = content_id(name)
        end)
    end

    vm:set_data(data)
    vm:write_to_map(true)
end

--- 시나리오용 지형: 플레이어 (center_x, center_z) 앞 성 발자국과 성문 앞 진입로 구간을 포함하는 61 x 71 영역
local function build_terrain(center_x, center_z, spec)
    local minp = { x = center_x - TERRAIN_HALF_WIDTH, y = TERRAIN_Y_MIN, z = center_z }
    local maxp = { x = center_x + TERRAIN_HALF_WIDTH, y = TERRAIN_Y_MAX, z = center_z + 70 }
    build_region(minp, maxp, spec)
    return minp, maxp
end

--- M3 이전부터 있던 성곽/기하 테스트용 평지 판: 지면 y=99 (풀), 그 위는 공기
function scenarios.build_flat_base(minp, maxp)
    build_region({ x = minp.x, y = TERRAIN_Y_MIN, z = minp.z }, { x = maxp.x, y = TERRAIN_Y_MAX, z = maxp.z },
        { height_at = function() return GROUND_TOP_Y end })
end

--- 지형 영역 전체의 노드 id 배열 (복구 비교용)
local function snapshot(minp, maxp)
    local vm = core.get_voxel_manip(minp, maxp)
    return vm:get_data()
end

local function same_snapshot(a, b)
    if #a ~= #b then
        return false
    end
    for i = 1, #a do
        if a[i] ~= b[i] then
            return false
        end
    end
    return true
end

--- 이름 규칙 대신 그룹으로 실제 나무/잎 노드를 찾는다. (이름 정렬 후 첫 번째: 항상 같은 결과)
local function first_node_with_group(group)
    local names = {}
    for name, definition in pairs(core.registered_nodes) do
        if (definition.groups[group] or 0) > 0 and definition.walkable ~= false then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    return names[1]
end

--------------------------------------------------------------------------------
-- 검증 도우미
--------------------------------------------------------------------------------

local function lower_median(values)
    table.sort(values)
    return values[math.floor((#values + 1) / 2)]
end

local function is_walkable(name)
    local definition = core.registered_nodes[name]
    return definition ~= nil and definition.walkable == true
end

--- 성공 시나리오 공통 검증: 바닥 판 높이, 공중 부양 없음, 성 안 매몰 없음.
local function check_built_site(env, label, center_x, center_z, spec)
    local min_x, min_z = footprint_of(center_x, center_z)
    local heights = {}
    for dz = 0, FOOTPRINT_SIZE - 1 do
        for dx = 0, FOOTPRINT_SIZE - 1 do
            heights[#heights + 1] = spec.height_at(min_x + dx, min_z + dz)
        end
    end
    local ground_y = lower_median(heights) -- 기준 높이: 아래 중앙값 (ground.median 과 같은 규칙)

    -- 바닥 판 위: 마당 한쪽 구석(성채에서 떨어진 곳)은 비어 있어야 한다. (매몰 없음)
    local courtyard_x, courtyard_z = min_x + 6, min_z + 6
    env.report(is_walkable(env.node_name_at(courtyard_x, ground_y, courtyard_z)),
        label .. ": 마당 바닥 판이 기준 지면 y=" .. ground_y .. " 에 있음")
    local buried = 0
    for y = ground_y + 1, ground_y + 3 do
        if env.node_name_at(courtyard_x, y, courtyard_z) ~= "air" then
            buried = buried + 1
        end
    end
    env.report(buried == 0, label .. ": 마당이 흙/나무로 막혀 있지 않음 (매몰 없음)")

    -- 모든 열: 실제 지면부터 바닥 판까지 빈칸/물 없이 단단해야 한다. (공중 부양 없음)
    local floating = 0
    for dz = 0, FOOTPRINT_SIZE - 1 do
        for dx = 0, FOOTPRINT_SIZE - 1 do
            local x, z = min_x + dx, min_z + dz
            for y = math.min(spec.height_at(x, z) + 1, ground_y), ground_y do
                if not is_walkable(env.node_name_at(x, y, z)) then
                    floating = floating + 1
                end
            end
        end
    end
    env.report(floating == 0, label .. ": 바닥 판 아래가 모두 채워짐 (비어 있는 칸 " .. floating .. ")")
    return ground_y, min_x, min_z
end

--- 성공해야 하는 시나리오: 짓기 -> 검증 -> undo 로 정확히 복구
local function run_success_scenario(env, name, center_x, center_z, spec, message_word)
    local label = "지면 보정 " .. name
    local minp, maxp = build_terrain(center_x, center_z, spec)
    local before = snapshot(minp, maxp)

    env.set_player_position(center_x, PLAYER_Y, center_z)
    local started = core.get_us_time()
    local ok, message = env.run_command("spawn_castle", "s")
    local elapsed_ms = (core.get_us_time() - started) / 1000
    core.log("action", "[SELFTEST] " .. label .. " 출력: " .. tostring(message))
    env.report(ok == true, label .. ": 성공")
    env.report(elapsed_ms < TIME_LIMIT_MS, string.format("%s: 1초 이내 (%.0f ms)", label, elapsed_ms))
    if not ok then
        return
    end

    if message_word then
        env.report(tostring(message):find(message_word, 1, true) ~= nil, label .. ": 메시지에 '" .. message_word .. "' 포함")
    end

    local ground_y, _, min_z = check_built_site(env, label, center_x, center_z, spec)
    -- 성문 바깥 지면(성문 방향 s 이므로 -z 쪽)에서 마당까지 걸어서 갈 수 있어야 한다. (진입로 검증)
    local start_z = min_z - WALK_START_DISTANCE
    local start = { x = center_x, y = spec.height_at(center_x, start_z) + 1, z = start_z }
    local goal = { x = center_x, y = ground_y + 1, z = min_z + 4 }
    local reached = engine_walk.can_reach(start, goal, { min_x = center_x - TERRAIN_HALF_WIDTH,
        max_x = center_x + TERRAIN_HALF_WIDTH, min_z = center_z, max_z = center_z + 70 })
    env.report(reached, label .. ": 성문 바깥 지면에서 마당까지 걸어서 도달")
    env.report(not same_snapshot(before, snapshot(minp, maxp)), label .. ": 지형이 실제로 바뀜")

    local undo_ok = env.run_command("undo_last", "")
    env.report(undo_ok == true, label .. ": undo_last 성공")
    env.report(same_snapshot(before, snapshot(minp, maxp)), label .. ": undo_last 로 기초까지 정확히 복구")
end

--- 거부되어야 하는 시나리오: 맵 변화 없음, 사유 문구 포함
local function run_reject_scenario(env, name, center_x, center_z, spec, expected_words, player_y)
    local label = "지면 보정 " .. name
    local minp, maxp = build_terrain(center_x, center_z, spec)
    local before = snapshot(minp, maxp)

    env.set_player_position(center_x, player_y or PLAYER_Y, center_z)
    local ok, message = env.run_command("spawn_castle", "s")
    core.log("action", "[SELFTEST] " .. label .. " 거부 사유: " .. tostring(message))
    env.report(ok == false, label .. ": 거부됨")
    local has_reason = false
    for _, word in ipairs(expected_words) do
        if tostring(message):find(word, 1, true) then
            has_reason = true
        end
    end
    env.report(has_reason, label .. ": 사유에 '" .. table.concat(expected_words, "' 또는 '") .. "' 포함")
    env.report(same_snapshot(before, snapshot(minp, maxp)), label .. ": 거부 시 맵이 바뀌지 않음")
end

--------------------------------------------------------------------------------
-- 시나리오 정의
--------------------------------------------------------------------------------

local function make_scenarios(center_x, center_z)
    local min_x, min_z = footprint_of(center_x, center_z)
    local center_footprint_x, center_footprint_z = min_x + 20, min_z + 20
    local function flat() return GROUND_TOP_Y end

    local tree_trunk = first_node_with_group("tree")
    local tree_leaves = first_node_with_group("leaves")

    return {
        {
            name = "완만한 경사", kind = "success",
            spec = { height_at = function(x) return 97 + math.floor((x - min_x) / 8) end },
        },
        {
            name = "언덕", kind = "success",
            spec = { height_at = function(x, z)
                local distance = math.sqrt((x - center_footprint_x) ^ 2 + (z - center_footprint_z) ^ 2)
                return 97 + math.max(0, 4 - math.floor(distance / 5))
            end },
        },
        {
            name = "구덩이", kind = "success",
            spec = { height_at = function(x, z)
                local in_pit = math.abs(x - center_footprint_x) < 5 and math.abs(z - center_footprint_z) < 5
                return in_pit and (GROUND_TOP_Y - 3) or GROUND_TOP_Y
            end },
        },
        {
            name = "모래 해변", kind = "success",
            spec = { height_at = flat, top = "mcl_core:sand" },
        },
        {
            name = "작은 연못", kind = "success",
            spec = {
                height_at = function(x, z)
                    local in_pond = math.abs(x - center_footprint_x) <= 1 and math.abs(z - center_footprint_z) <= 1
                    return in_pond and (GROUND_TOP_Y - 3) or GROUND_TOP_Y
                end,
                liquid_at = function(x, z)
                    local in_pond = math.abs(x - center_footprint_x) <= 1 and math.abs(z - center_footprint_z) <= 1
                    return in_pond and { name = "mcl_core:water_source", top_y = GROUND_TOP_Y } or nil
                end,
            },
        },
        {
            name = "숲", kind = "success",
            spec = {
                height_at = flat,
                decorate = function(put)
                    if not tree_trunk or not tree_leaves then
                        return
                    end
                    for tree_z = min_z + 3, min_z + FOOTPRINT_SIZE - 4, 6 do
                        for tree_x = min_x + 3, min_x + FOOTPRINT_SIZE - 4, 6 do
                            for y = GROUND_TOP_Y + 1, GROUND_TOP_Y + 4 do
                                put(tree_x, y, tree_z, tree_trunk)
                            end
                            for leaf_x = tree_x - 1, tree_x + 1 do
                                for leaf_z = tree_z - 1, tree_z + 1 do
                                    put(leaf_x, GROUND_TOP_Y + 5, leaf_z, tree_leaves)
                                end
                            end
                        end
                    end
                end,
            },
        },
        {
            name = "가파른 경사", kind = "reject", words = { "편차" },
            spec = { height_at = function(x) return 90 + math.floor((x - min_x) / 3) end },
        },
        {
            name = "호수", kind = "reject", words = { "물" },
            spec = {
                height_at = function(x, z)
                    local in_lake = math.abs(x - center_footprint_x) <= 15 and math.abs(z - center_footprint_z) <= 15
                    return in_lake and (GROUND_TOP_Y - 4) or GROUND_TOP_Y
                end,
                liquid_at = function(x, z)
                    local in_lake = math.abs(x - center_footprint_x) <= 15 and math.abs(z - center_footprint_z) <= 15
                    return in_lake and { name = "mcl_core:water_source", top_y = GROUND_TOP_Y } or nil
                end,
            },
        },
        {
            name = "용암", kind = "reject", words = { "용암" },
            spec = {
                height_at = function(x, z)
                    local in_pool = math.abs(x - center_footprint_x) <= 1 and math.abs(z - center_footprint_z) <= 1
                    return in_pool and (GROUND_TOP_Y - 3) or GROUND_TOP_Y
                end,
                liquid_at = function(x, z)
                    local in_pool = math.abs(x - center_footprint_x) <= 1 and math.abs(z - center_footprint_z) <= 1
                    return in_pool and { name = "mcl_core:lava_source", top_y = GROUND_TOP_Y - 1 } or nil
                end,
            },
        },
        {
            name = "공중(지반 없음)", kind = "reject", words = { "지반", "지형" }, player_y = 125,
            spec = { height_at = flat },
        },
        -- 성문 진입로 (ORD-016): 성문 방향 s 의 바깥은 z < min_z
        {
            name = "성문 앞 5칸 낮음", kind = "success", message_word = "내리막",
            spec = { height_at = function(_, z) return z < min_z and (GROUND_TOP_Y - 5) or GROUND_TOP_Y end },
        },
        {
            name = "성문 앞 6칸 높음", kind = "success", message_word = "오르막",
            spec = { height_at = function(_, z) return z < min_z and (GROUND_TOP_Y + 6) or GROUND_TOP_Y end },
        },
        {
            name = "z 방향 경사", kind = "success", message_word = "성문 진입로",
            spec = { height_at = function(_, z) return 97 + math.floor((z - min_z) / 7) end },
        },
        {
            name = "성문 앞 너무 높음", kind = "reject", words = { "성문 앞" },
            spec = { height_at = function(_, z) return z < min_z and (GROUND_TOP_Y + 17) or GROUND_TOP_Y end },
        },
    }
end

--- 시나리오 실행. 지면 보정이 꺼져 있으면 건너뛴다.
function scenarios.run_ground_adjust(env)
    local slot = 0
    local count = 0
    for _, center_z in ipairs(SCENARIO_ROW_Z) do
        for column = 0, 4 do
            slot = slot + 1
            local center_x = SCENARIO_FIRST_X + column * SCENARIO_COLUMN_SPACING
            local scenario = make_scenarios(center_x, center_z)[slot]
            if scenario then
                count = count + 1
                if scenario.kind == "success" then
                    run_success_scenario(env, scenario.name, center_x, center_z, scenario.spec, scenario.message_word)
                else
                    run_reject_scenario(env, scenario.name, center_x, center_z, scenario.spec,
                        scenario.words, scenario.player_y)
                end
            end
        end
    end
    env.report(count == 14, "지면 보정 시나리오 14종 실행")
end

--------------------------------------------------------------------------------
-- 결정적 배치 격자 (FR-6): 엔진의 PcgRandom 으로 확인
--------------------------------------------------------------------------------

--- grid.lua 는 의존성이 없는 순수 모듈이므로 직접 불러온다.
local function load_grid()
    local chunk = assert(loadfile(core.get_modpath("ai_worldgen") .. "/grid.lua"))
    return chunk(function(name) error("grid.lua 는 import 를 쓰지 않아야 함: " .. name) end)
end

local function plans_equal(a, b)
    return a.has_castle == b.has_castle and a.x == b.x and a.z == b.z and a.facing == b.facing
end

function scenarios.run_grid_checks(env)
    local grid = load_grid()
    local params = {
        world_seed = 20260101,
        region_size = 256,
        castle_size = 40,
        density = 0.05,
        rng_factory = function(seed) return PcgRandom(seed) end,
    }

    -- 같은 구역은 호출할 때마다 같은 계획이어야 한다 (청크 처리 순서와 무관).
    local deterministic, inside_region, castle_total, region_total = true, true, 0, 0
    for region_z = -20, 19 do
        for region_x = -20, 19 do
            local first = grid.plan_region(params, region_x, region_z)
            local second = grid.plan_region(params, region_x, region_z)
            deterministic = deterministic and plans_equal(first, second)
            region_total = region_total + 1
            if first.has_castle then
                castle_total = castle_total + 1
                local low, high = grid.region_bounds(region_x, region_z, params.region_size)
                inside_region = inside_region and first.x >= low.x and first.z >= low.z
                    and first.x + first.size - 1 <= high.x and first.z + first.size - 1 <= high.z
            end
        end
    end
    env.report(deterministic, "배치 격자(PcgRandom): 같은 구역은 항상 같은 계획")
    env.report(inside_region, "배치 격자(PcgRandom): 성 발자국이 자기 구역 안에 있음")
    env.report(castle_total >= 40 and castle_total <= 130,
        string.format("배치 격자(PcgRandom): 밀도 5%% 근처 (%d/%d 구역)", castle_total, region_total))

    -- 청크(80칸) 조회 결과 == 모든 구역을 전수 검사한 결과
    local matches = true
    for chunk_z = -3, 3 do
        for chunk_x = -3, 3 do
            local minp = { x = -32 + chunk_x * 80, y = 0, z = -32 + chunk_z * 80 }
            local maxp = { x = minp.x + 79, y = 79, z = minp.z + 79 }
            local found = grid.castles_overlapping(minp, maxp, params)
            local expected = 0
            for region_z = -4, 4 do
                for region_x = -4, 4 do
                    local plan = grid.plan_region(params, region_x, region_z)
                    if plan.has_castle and grid.footprint_overlaps(plan, minp, maxp) then
                        expected = expected + 1
                    end
                end
            end
            matches = matches and #found == expected
        end
    end
    env.report(matches, "배치 격자(PcgRandom): 청크 조회가 전수 검사와 일치")
end

return scenarios
