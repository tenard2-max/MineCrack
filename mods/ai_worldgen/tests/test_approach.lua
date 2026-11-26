-- tests/test_approach.lua
-- 성문 진입로(approach.lua) 검증 (ORD-016).
--   1) 계획: 단차별 방향, 길이, 불필요 판정, 거부 사유 (순수 함수, 가짜 지면 함수)
--   2) 정렬: 진입로 폭 중심이 4방향 모두 실제 성문과 일치
--   3) 통합: 경사지에서 성문 바깥 지면에서 마당까지 걸어서 도달 (tests/walk.lua BFS), 단차 3칸 이상 포함
--   4) 안전: 공중 부양 없음, 머리 위 공간, 계단 방향, 거부 시 맵 불변

local helpers = require("helpers")
local builder = require("terrain_builder")
local ground = require("ground")
local approach = require("approach")
local placement = require("placement")
local structures = require("structures")
local transform = require("transform")
local walk = require("walk")

local ids = helpers.ids
local get = helpers.get
local assert_equal = helpers.assert_equal
local assert_true = helpers.assert_true

local BASE = builder.BASE_HEIGHT
local FOOTPRINT_X, FOOTPRINT_Z, SIZE = builder.FOOTPRINT_X, builder.FOOTPRINT_Z, builder.SIZE
local PLAYER_ORIGIN = { x = FOOTPRINT_X, y = builder.PLAYER_Y, z = FOOTPRINT_Z }
local LAYOUT = structures.castle_layout(structures.CASTLE_DEFAULT_SIZE, structures.CASTLE_DEFAULT_HEIGHT)
local DEFAULT_MAX_LENGTH = 16
local classifier = ground.make_classifier(ids, { ignore_id = ids.ignore })

local function gate_of(facing)
    return approach.gate_geometry(PLAYER_ORIGIN, SIZE, facing, LAYOUT.gate_center, LAYOUT.gate_half_width)
end

local function settings_for(facing, max_length, extra)
    local settings = { max_slope = 6, max_water_ratio = 0.05, reference = "median",
        approach = { facing = facing, gate_center = LAYOUT.gate_center, half_width = LAYOUT.gate_half_width,
            max_length = max_length or DEFAULT_MAX_LENGTH } }
    for key, value in pairs(extra or {}) do
        settings[key] = value
    end
    return settings
end

-- 성을 놓는다 (진입로 포함). 반환: site | nil, 사유
local function build_with_approach(ctx, facing, max_length)
    local site, reason = placement.level_site(ctx, PLAYER_ORIGIN, SIZE, classifier, settings_for(facing, max_length))
    if not site then
        return nil, reason
    end
    structures.castle(ctx, site.origin, { facing = facing })
    return site
end

-- 성문 바깥 멀리(d = START_DISTANCE)의 지면에서 출발해 마당(성문 안쪽 4칸)에 걸어서 도달하는가
local START_DISTANCE = 17
local function outside_reaches_courtyard(ctx, site, facing, height_at)
    local gate = gate_of(facing)
    local sx, sz = approach.lane_cell(gate, START_DISTANCE, 0)
    local start = { x = sx, y = height_at(sx, sz) + 1, z = sz }
    local visited = walk.reachable(ctx, start)
    local gx, gz = approach.lane_cell(gate, -4, 0)
    for _, cell in pairs(visited) do
        if cell.x == gx and cell.z == gz and cell.y == site.origin.y then
            return true, visited
        end
    end
    return false, walk.highest_reached(visited)
end

-- 진입로 계단 아래는 단단하게 채워져 있고(공중 부양 없음), 위 4칸은 비어 있어야 한다.
local function assert_ramp_is_supported_and_clear(ctx, plan)
    for _, cell in ipairs(plan.cells) do
        if cell.stair_y then
            for y = cell.height + 1, cell.stair_y - 1 do
                assert_equal(get(ctx, cell.x, y, cell.z), ids.cobble,
                    string.format("계단 아래 채움 (%d,%d,%d)", cell.x, y, cell.z))
            end
            assert_equal(get(ctx, cell.x, cell.stair_y, cell.z), ids.stair_stonebrick,
                string.format("계단 노드 (%d,%d,%d)", cell.x, cell.stair_y, cell.z))
            for y = cell.stair_y + 1, cell.stair_y + approach.HEADROOM do
                assert_equal(get(ctx, cell.x, y, cell.z), ids.air,
                    string.format("계단 위 공간 (%d,%d,%d)", cell.x, y, cell.z))
            end
            local facedir = ctx.param2[ctx.area:index(cell.x, cell.stair_y, cell.z)]
            assert_equal(facedir, transform.dir_to_facedir(cell.rise_dx, cell.rise_dz), "계단 방향(param2)")
        end
    end
end

-- 지형 함수
local function slope_z(_, z) return BASE - 3 + math.floor((z - FOOTPRINT_Z) / 7) end
local function slope_x(x) return BASE - 2 + math.floor((x - FOOTPRINT_X) / 8) end
local function diagonal(x, z) return BASE - 3 + math.floor(((x - FOOTPRINT_X) + (z - FOOTPRINT_Z)) / 14) end

-- 발자국은 평지(BASE)이고, 지정한 방향 바깥은 BASE + offset 인 지형 (성문 바로 앞에서 갑자기 오르내림)
local function flat_with_outside(facing, offset)
    local out_dx, out_dz = transform.facing_to_dir(facing)
    return function(x, z)
        local outside = (out_dx < 0 and x < FOOTPRINT_X) or (out_dx > 0 and x >= FOOTPRINT_X + SIZE)
            or (out_dz < 0 and z < FOOTPRINT_Z) or (out_dz > 0 and z >= FOOTPRINT_Z + SIZE)
        return outside and (BASE + offset) or BASE
    end
end

local tests = {}

--------------------------------------------------------------------------------
-- 1) 계획 (가짜 지면 함수)
--------------------------------------------------------------------------------

-- 성문 방향 s 에서 d 칸 나간 열의 지면 높이를 d 로 정하는 가짜 지면 함수
local function ground_by_distance(heights_by_d)
    local gate = gate_of("s")
    return function(x, z)
        local d = gate.edge_z - z
        if x < gate.edge_x - gate.lane_radius or x > gate.edge_x + gate.lane_radius or d < 1 then
            return "ok", 0, false, false
        end
        return "ok", heights_by_d(d), false, false
    end
end

function tests.step_of_one_or_less_needs_no_approach()
    local plate = 24
    for _, step in ipairs({ -1, 0, 1 }) do
        local plan = approach.plan(gate_of("s"), plate, ground_by_distance(function() return plate + step end), 16)
        assert_true(plan and plan.needed == false, "단차 " .. step .. " 은 진입로 불필요")
        assert_equal(plan.step, step, "단차 기록")
    end
end

function tests.drop_of_two_makes_a_two_step_downhill_ramp()
    local plan = approach.plan(gate_of("s"), 24, ground_by_distance(function() return 22 end), 16)
    assert_true(plan.needed, "진입로 필요")
    assert_equal(plan.direction, "down", "내리막")
    assert_equal(plan.length, 2, "길이 2 (경사 45도라 길이는 단차와 같다)")
    assert_equal(plan.cells[1].stair_y, 24, "첫 계단 칸은 바닥 판과 같은 높이")
    -- 마지막 칸 도착 줄이 있다: 폭 7 x (길이 + 1)
    assert_equal(#plan.cells, 7 * 3, "계단 줄 + 도착 줄")
end

function tests.downhill_ramp_length_equals_the_drop()
    -- 지면이 바닥 판보다 6 낮은 평지: 계단 칸 y = 24 - d + 1, 도착 지면 18 -> delta = L - 7, L = 6 에서 -1
    local plan = approach.plan(gate_of("s"), 24, ground_by_distance(function() return 18 end), 16)
    assert_equal(plan.length, 6, "길이")
    assert_equal(plan.cells[1].rise_dz, 1, "내리막 계단은 높은 쪽이 성문(안쪽, 남쪽 성문이면 +z)")
end

function tests.higher_outside_ground_makes_an_uphill_trench()
    local plan = approach.plan(gate_of("s"), 24, ground_by_distance(function() return 30 end), 16)
    assert_equal(plan.direction, "up", "오르막 홈")
    assert_equal(plan.length, 6, "계단 칸 y = 24 + d 가 지면 30 에 닿을 때까지")
    assert_equal(plan.cells[1].stair_y, 25, "첫 계단은 바닥 판 위 1칸")
    assert_equal(plan.cells[1].rise_dz, -1, "오르막 계단은 높은 쪽이 바깥")
end

function tests.ramp_follows_a_rising_slope_outside()
    -- 바깥 지면이 d 마다 1씩 오르면 (경사 45도) 계단과 지면이 같은 기울기라 도착 조건을 만족하는 d 가 없다 -> 상한 초과
    local plan, reason = approach.plan(gate_of("s"), 24, ground_by_distance(function(d) return 25 + d end), 8)
    assert_true(plan == nil and reason:find("진입로가 8칸을 넘게", 1, true) ~= nil,
        "같은 기울기로 계속 오르는 지형은 길이 상한으로 거부: " .. tostring(reason))
end

function tests.length_cap_rejects_with_numbers_and_the_setting_name()
    local plan, reason = approach.plan(gate_of("s"), 24, ground_by_distance(function() return 24 + 14 end), 8)
    assert_true(plan == nil, "거부")
    local mentions_all = reason:find("14", 1, true) and reason:find("8칸", 1, true)
        and reason:find("approach_max_length", 1, true)
    assert_true(mentions_all,
        "단차, 상한, 설정 이름 안내: " .. tostring(reason))
    local ok_plan = approach.plan(gate_of("s"), 24, ground_by_distance(function() return 24 + 14 end), 16)
    assert_equal(ok_plan.length, 14, "상한 16 이면 길이 14")
end

function tests.lava_in_the_lane_is_rejected_but_lava_beside_it_is_ignored()
    local gate = gate_of("s")
    local function lava_at(lateral)
        return function(x, z)
            local d = gate.edge_z - z
            if d >= 1 and x - gate.edge_x == lateral then
                return "ok", 20, false, true
            end
            return "ok", 20, false, false
        end
    end
    local plan, reason = approach.plan(gate, 24, lava_at(3), 16)
    assert_true(plan == nil and reason:find("용암", 1, true) ~= nil, "폭 안의 용암은 거부")
    local beside = approach.plan(gate, 24, lava_at(gate.lane_radius + 1), 16)
    assert_true(beside ~= nil, "폭 밖의 용암은 무시")
end

function tests.unreadable_columns_are_rejected_with_a_reason()
    local gate = gate_of("s")
    local function status_at(status)
        return function() return status, nil, false, false end
    end
    for status, word in pairs({ ignored = "만들어지지", not_found = "지반", above_range = "위쪽 끝" }) do
        local plan, reason = approach.plan(gate, 24, status_at(status), 16)
        assert_true(plan == nil and reason:find(word, 1, true) ~= nil, status .. " 사유: " .. tostring(reason))
    end
end

--------------------------------------------------------------------------------
-- 2) 정렬: 진입로 폭이 실제 성문과 같은 칸에 있다
--------------------------------------------------------------------------------

function tests.lane_center_lines_up_with_the_gate_opening_for_all_four_facings()
    for _, facing in ipairs({ "s", "w", "n", "e" }) do
        local ctx = builder.new(function() return BASE end)
        local site = build_with_approach(ctx, facing)
        local gate = gate_of(facing)
        local y = site.origin.y
        for lateral = -LAYOUT.gate_half_width, LAYOUT.gate_half_width do
            for inward = 0, LAYOUT.wall_thickness - 1 do
                local x, z = approach.lane_cell(gate, -inward, lateral)
                assert_equal(get(ctx, x, y, z), ids.air, string.format("%s: 성문 통로 (%d,%d)", facing, x, z))
            end
        end
        local wall_x, wall_z = approach.lane_cell(gate, 0, LAYOUT.gate_half_width + 1)
        assert_equal(get(ctx, wall_x, y, wall_z), ids.stonebrick, facing .. ": 성문 옆은 벽")
    end
end

function tests.lane_cell_is_outside_the_footprint_for_all_facings()
    for _, facing in ipairs({ "s", "w", "n", "e" }) do
        local gate = gate_of(facing)
        for lateral = -gate.lane_radius, gate.lane_radius do
            local x, z = approach.lane_cell(gate, 1, lateral)
            local inside = x >= FOOTPRINT_X and x < FOOTPRINT_X + SIZE and z >= FOOTPRINT_Z and z < FOOTPRINT_Z + SIZE
            assert_true(not inside, facing .. ": 진입로 첫 칸은 발자국 밖")
        end
    end
end

function tests.survey_bounds_extends_toward_the_gate_only()
    local base_min, base_max = placement.survey_bounds(PLAYER_ORIGIN, SIZE, 25, 6)
    for facing, axis_sign in pairs({ s = { "z", -1 }, n = { "z", 1 }, w = { "x", -1 }, e = { "x", 1 } }) do
        local minp, maxp = placement.survey_bounds(PLAYER_ORIGIN, SIZE, 25, 6, { facing = facing, max_length = 16 })
        local axis, sign = axis_sign[1], axis_sign[2]
        if sign < 0 then
            assert_equal(minp[axis], base_min[axis] - 17, facing .. ": 성문 쪽으로 17칸 확장")
            assert_equal(maxp[axis], base_max[axis], facing .. ": 반대쪽은 그대로")
        else
            assert_equal(maxp[axis], base_max[axis] + 17, facing .. ": 성문 쪽으로 17칸 확장")
            assert_equal(minp[axis], base_min[axis], facing .. ": 반대쪽은 그대로")
        end
        assert_equal(minp.y, base_min.y, "y 범위는 그대로")
    end
end

--------------------------------------------------------------------------------
-- 3) 통합: 경사지에서 걸어서 도달
--------------------------------------------------------------------------------

local function assert_reachable_on(label, height_at, facing, expect)
    local ctx = builder.new(height_at)
    local site, reason = build_with_approach(ctx, facing)
    assert_true(site ~= nil, label .. ": 배치되어야 함: " .. tostring(reason))
    local ok, detail = outside_reaches_courtyard(ctx, site, facing, height_at)
    assert_true(ok, label .. ": 성문 바깥 지면에서 마당까지 걸어서 도달 (" .. tostring(detail) .. ")")
    if site.approach.needed then
        assert_ramp_is_supported_and_clear(ctx, site.approach)
    end
    if expect then
        assert_equal(site.approach.needed, expect.needed, label .. ": 진입로 필요 여부")
        if expect.direction then
            assert_equal(site.approach.direction, expect.direction, label .. ": 방향")
        end
        if expect.length then
            assert_equal(site.approach.length, expect.length, label .. ": 길이")
        end
    end
    return site, ctx
end

function tests.flat_ground_needs_no_approach_and_is_walkable()
    assert_reachable_on("평지", function() return BASE end, "s", { needed = false })
end

function tests.single_step_outside_is_walkable_without_approach()
    assert_reachable_on("한 칸 낮음", flat_with_outside("s", -1), "s", { needed = false })
    assert_reachable_on("한 칸 높음", flat_with_outside("s", 1), "s", { needed = false })
end

function tests.drop_of_five_outside_the_gate_gets_a_downhill_ramp()
    assert_reachable_on("바깥 5칸 낮음", flat_with_outside("s", -5), "s", { needed = true, direction = "down", length = 5 })
end

function tests.wall_of_earth_six_high_outside_the_gate_gets_an_uphill_trench()
    assert_reachable_on("바깥 6칸 높음", flat_with_outside("s", 6), "s", { needed = true, direction = "up", length = 6 })
end

function tests.step_of_three_or_more_is_walkable_for_every_facing()
    for _, facing in ipairs({ "s", "w", "n", "e" }) do
        for _, offset in ipairs({ -3, -4, 3, 4, 8, -8 }) do
            local label = string.format("%s 방향 단차 %d", facing, offset)
            local site = assert_reachable_on(label, flat_with_outside(facing, offset), facing, { needed = true })
            assert_true(site.approach.length >= 1, label .. ": 길이 1 이상")
        end
    end
end

function tests.slopes_make_the_gate_reachable_for_every_facing()
    for name, height_at in pairs({ z_slope = slope_z, x_slope = slope_x, diagonal = diagonal }) do
        for _, facing in ipairs({ "s", "w", "n", "e" }) do
            assert_reachable_on(name .. "/" .. facing, height_at, facing)
        end
    end
end

function tests.gate_on_the_z_slope_that_failed_before_is_now_reachable()
    -- M4 에서는 성문 앞 땅이 마당 바닥보다 3칸 낮아 걸어 들어가지 못했던 지형 (DEC-022 의 한계)
    local site = assert_reachable_on("z 경사 남쪽 성문", slope_z, "s")
    assert_true(site.approach.needed and site.approach.direction == "down", "내리막 진입로")
end

function tests.approach_also_reaches_the_keep_roof_from_outside()
    local height_at = flat_with_outside("s", -5)
    local ctx = builder.new(height_at)
    local site = build_with_approach(ctx, "s")
    local ok, visited = outside_reaches_courtyard(ctx, site, "s", height_at)
    assert_true(ok, "마당 도달")
    local roof_feet_y = site.origin.y + LAYOUT.roof_y + 1
    local on_roof = false
    for _, cell in pairs(visited) do
        if cell.y == roof_feet_y and cell.x >= FOOTPRINT_X + LAYOUT.keep_start
            and cell.x <= FOOTPRINT_X + LAYOUT.keep_end
            and cell.z >= FOOTPRINT_Z + LAYOUT.keep_start
            and cell.z <= FOOTPRINT_Z + LAYOUT.keep_end then
            on_roof = true
        end
    end
    assert_true(on_roof, "성문 바깥에서 출발해 성채 지붕까지 걸어서 도달")
end

function tests.without_the_approach_a_three_step_drop_is_not_walkable()
    -- 음성 대조군: 진입로가 없으면 같은 지형에서 못 들어간다 (걷기 검사가 실제로 단차를 잡아냄)
    local height_at = flat_with_outside("s", -5)
    local ctx = builder.new(height_at)
    local settings = settings_for("s")
    settings.approach = nil
    local site = placement.level_site(ctx, PLAYER_ORIGIN, SIZE, classifier, settings)
    structures.castle(ctx, site.origin, { facing = "s" })
    local ok = outside_reaches_courtyard(ctx, site, "s", height_at)
    assert_true(not ok, "진입로가 없으면 도달 불가")
end

function tests.approach_trees_in_the_lane_are_cleared()
    local height_at = flat_with_outside("s", -5)
    local ctx = builder.new(height_at)
    local gate = gate_of("s")
    local tx, tz = approach.lane_cell(gate, 2, 0)
    builder.add_tree(ctx, tx, tz, BASE - 5)
    local site = build_with_approach(ctx, "s")
    assert_ramp_is_supported_and_clear(ctx, site.approach)
    assert_true(outside_reaches_courtyard(ctx, site, "s", height_at), "나무가 있어도 걸어서 도달")
end

function tests.approach_only_writes_inside_the_lane_and_the_footprint()
    local height_at = flat_with_outside("s", -5)
    local ctx = builder.new(height_at)
    local before = builder.snapshot(ctx)
    local site = build_with_approach(ctx, "s")
    local gate = gate_of("s")
    local allowed_min_z = gate.edge_z - (site.approach.length + 1)
    for x = 0, 79 do
        for z = 0, 79 do
            local in_footprint = x >= FOOTPRINT_X and x < FOOTPRINT_X + SIZE
                and z >= FOOTPRINT_Z and z < FOOTPRINT_Z + SIZE
            local in_lane = math.abs(x - gate.edge_x) <= gate.lane_radius and z >= allowed_min_z and z < FOOTPRINT_Z
            if not in_footprint and not in_lane then
                for y = 0, 59 do
                    local index = ctx.area:index(x, y, z)
                    assert_equal(ctx.data[index], before[index], string.format("범위 밖 쓰기 (%d,%d,%d)", x, y, z))
                end
            end
        end
    end
end

--------------------------------------------------------------------------------
-- 4) 거부: 맵은 바뀌지 않는다
--------------------------------------------------------------------------------

function tests.too_long_approach_rejects_the_whole_castle_and_leaves_the_map_untouched()
    local height_at = flat_with_outside("s", 14)
    local ctx = builder.new(height_at)
    local before = builder.snapshot(ctx)
    local site, reason = build_with_approach(ctx, "s", 8)
    assert_true(site == nil and reason:find("진입로", 1, true) ~= nil, "진입로 길이 상한 거부: " .. tostring(reason))
    assert_true(builder.same(ctx, before), "거부 시 기초도 쓰지 않음")
end

function tests.lava_in_the_lane_rejects_and_leaves_the_map_untouched()
    local height_at = flat_with_outside("s", -5)
    local ctx = builder.new(height_at)
    local gate = gate_of("s")
    local lx, lz = approach.lane_cell(gate, 2, 1)
    builder.fill(ctx, ids.lava, lx, BASE - 4, lz, lx, BASE - 4, lz)
    local before = builder.snapshot(ctx)
    local site, reason = build_with_approach(ctx, "s")
    assert_true(site == nil and reason:find("용암", 1, true) ~= nil, "용암 거부: " .. tostring(reason))
    assert_true(builder.same(ctx, before), "맵 불변")
end

function tests.unloaded_lane_is_rejected_not_built_blindly()
    local height_at = flat_with_outside("s", -5)
    -- 영역이 성 발자국까지만 있고 바깥(진입로 구간)이 없는 버퍼
    local ctx = builder.new(height_at, { area_min = { x = 10, y = 0, z = 20 }, area_max = { x = 70, y = 59, z = 79 } })
    local before = builder.snapshot(ctx)
    local site, reason = build_with_approach(ctx, "s")
    assert_true(site == nil and reason:find("만들어지지", 1, true) ~= nil, "읽을 수 없는 구역으로 거부: " .. tostring(reason))
    assert_true(builder.same(ctx, before), "맵 불변")
end

function tests.level_site_without_approach_settings_is_unchanged()
    local ctx = builder.new(slope_z)
    local settings = settings_for("s")
    settings.approach = nil
    local site = placement.level_site(ctx, PLAYER_ORIGIN, SIZE, classifier, settings)
    assert_true(site.approach == nil and site.approach_nodes == nil, "진입로 정보 없음")
end

return tests
