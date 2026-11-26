-- tests/test_structures.lua
-- structures.castle (FR-4) 검증: 4방향 회전, 범위 반환, 성문 개방, 횃불 접촉,
-- 3층 꼭대기까지 보행 가능성(BFS), 버퍼 밖 쓰기 없음.

local helpers = require("helpers")
local structures = require("structures")
local transform = require("transform")
local walk = require("walk")

local ids = helpers.ids
local get = helpers.get
local assert_equal = helpers.assert_equal
local assert_true = helpers.assert_true

local AREA_MIN = { x = 0, y = 0, z = 0 }
local AREA_MAX = { x = 69, y = 45, z = 69 }
local ORIGIN = { x = 12, y = 10, z = 12 }
local FACINGS = { "s", "w", "n", "e" }

-- wallmounted 값 -> 벽이 있는 쪽 방향 (Luanti 규칙을 테스트에서 따로 적어 둔다)
local WALL_DIRECTION = { [2] = { 1, 0 }, [3] = { -1, 0 }, [4] = { 0, 1 }, [5] = { 0, -1 } }
-- 방향 -> facedir (Luanti 규칙)
local function expected_facedir(dx, dz)
    if math.abs(dx) > math.abs(dz) then
        return dx > 0 and 1 or 3
    end
    return dz > 0 and 0 or 2
end

-- 지면(origin.y - 1 높이)을 돌로 깔고 성을 지은 ctx 를 돌려준다.
local function build_castle(facing, opts, area_min, area_max)
    local ctx = helpers.new_ctx(area_min or AREA_MIN, area_max or AREA_MAX)
    local lo, hi = ctx.area.MinEdge, ctx.area.MaxEdge
    for x = lo.x, hi.x do
        for z = lo.z, hi.z do
            if ORIGIN.y - 1 >= lo.y and ORIGIN.y - 1 <= hi.y then
                ctx.data[ctx.area:index(x, ORIGIN.y - 1, z)] = ids.stone
            end
        end
    end
    local castle_opts = opts or {}
    castle_opts.facing = facing
    local bounds, details = structures.castle(ctx, ORIGIN, castle_opts)
    return ctx, bounds, details
end

-- 로컬 칸(표준 방향 좌표) -> 월드 칸
local function local_to_world(local_x, local_z, turns, size)
    local rx, rz = transform.rotate_cell(local_x, local_z, size, turns)
    return ORIGIN.x + rx, ORIGIN.z + rz
end

-- 성문 바깥 3칸 지점(지면 위)에서 출발할 칸
local function outside_gate_start(details)
    local layout = details.layout
    local x, z = local_to_world(layout.gate_center, -3, details.turns, layout.size)
    return { x = x, y = ORIGIN.y, z = z }
end

-- 성채 발자국(월드 좌표 최소/최대)
local function keep_world_box(details)
    local layout = details.layout
    local ax, az = local_to_world(layout.keep_start, layout.keep_start, details.turns, layout.size)
    local bx, bz = local_to_world(layout.keep_end, layout.keep_end, details.turns, layout.size)
    return math.min(ax, bx), math.max(ax, bx), math.min(az, bz), math.max(az, bz)
end
local function reached_height_in_keep(visited, details, feet_y)
    local x1, x2, z1, z2 = keep_world_box(details)
    for _, cell in pairs(visited) do
        if cell.y == feet_y and cell.x >= x1 and cell.x <= x2 and cell.z >= z1 and cell.z <= z2 then
            return true
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- 테스트
--------------------------------------------------------------------------------

local tests = {}

function tests.layout_fits_for_all_allowed_sizes_and_heights()
    for _, size in ipairs({ 32, 33, 34, 40, 41, 64, 100, 128 }) do
        for _, height in ipairs({ 20, 21, 25, 26, 30, 45, 64 }) do
            local layout = structures.castle_layout(size, height)
            local tag = string.format(" (size=%d, height=%d)", size, height)
            assert_true(layout.tower_top + 1 <= height - 1, "망루 성가퀴가 높이 안에 들어감" .. tag)
            assert_true(layout.roof_y + 1 <= height - 1, "성채 성가퀴가 높이 안에 들어감" .. tag)
            assert_true(layout.wall_height + 1 <= height - 1, "외벽 성가퀴가 높이 안에 들어감" .. tag)
            assert_true(layout.gate_height >= 5, "성문 높이 5 이상" .. tag)
            assert_true(layout.gate_height <= layout.wall_height - 3, "성문 위에 벽이 남음" .. tag)
            assert_true(layout.story_height >= 5, "층고 5 이상" .. tag)
            -- 성채가 외벽, 망루와 겹치지 않음
            local inner_min = layout.wall_thickness
            assert_true(layout.keep_start >= 2 * layout.tower_radius + 1, "성채가 망루 영역 밖" .. tag)
            assert_true(layout.keep_start > inner_min + 2, "성채 앞에 마당이 있음" .. tag)
            assert_true(layout.keep_end < size - 1 - inner_min - 2, "성채 뒤에 마당이 있음" .. tag)
            -- 나선 계단이 성채 내부(벽 안쪽)에 들어감
            local inner_first = layout.keep_start + layout.keep_wall
            local inner_last = layout.keep_end - layout.keep_wall
            assert_true(layout.keep_center - layout.stair_radius >= inner_first, "계단이 성채 내부 왼쪽 안" .. tag)
            assert_true(layout.keep_center + layout.stair_radius <= inner_last, "계단이 성채 내부 오른쪽 안" .. tag)
            -- 층 바닥 판은 오름차순이고 지붕이 가장 위
            assert_true(layout.slab_y[1] < layout.slab_y[2] and layout.slab_y[2] < layout.slab_y[3], "바닥 순서")
            assert_true(layout.slab_y[3] < layout.roof_y, "지붕이 맨 위")
        end
    end
end

function tests.default_castle_is_40_by_40_by_25()
    local layout = structures.castle_layout(structures.CASTLE_DEFAULT_SIZE, structures.CASTLE_DEFAULT_HEIGHT)
    assert_equal(layout.size, 40, "기본 가로/세로")
    assert_equal(layout.height, 25, "기본 높이")
    assert_equal(layout.keep_size, 16, "성채 16x16")
    assert_equal(layout.roof_y, 21, "성채 지붕 높이")
    assert_equal(#layout.slab_y, 3, "3층")
end

function tests.returns_bounds_and_writes_nothing_outside()
    for _, facing in ipairs(FACINGS) do
        local ctx = helpers.new_ctx(AREA_MIN, AREA_MAX)
        for i = 1, ctx.area.volume do
            ctx.data[i] = ids.stone -- 영역 전체를 돌로 채워 두면 어떤 쓰기든 값이 바뀌어 드러남
        end
        local bounds = structures.castle(ctx, ORIGIN, { facing = facing })
        assert_equal(bounds.minp.x, ORIGIN.x, "minp.x " .. facing)
        assert_equal(bounds.minp.y, ORIGIN.y - 1, "minp.y: 바닥 판 포함 " .. facing)
        assert_equal(bounds.minp.z, ORIGIN.z, "minp.z " .. facing)
        assert_equal(bounds.maxp.x, ORIGIN.x + 39, "maxp.x " .. facing)
        assert_equal(bounds.maxp.y, ORIGIN.y + 24, "maxp.y " .. facing)
        assert_equal(bounds.maxp.z, ORIGIN.z + 39, "maxp.z " .. facing)

        local changed_inside = 0
        for x = AREA_MIN.x, AREA_MAX.x do
            for y = AREA_MIN.y, AREA_MAX.y do
                for z = AREA_MIN.z, AREA_MAX.z do
                    local changed = get(ctx, x, y, z) ~= ids.stone
                    local inside = x >= bounds.minp.x and x <= bounds.maxp.x
                        and y >= bounds.minp.y and y <= bounds.maxp.y
                        and z >= bounds.minp.z and z <= bounds.maxp.z
                    if changed then
                        changed_inside = changed_inside + 1
                        assert_true(inside, string.format("범위 밖 쓰기 (%d,%d,%d) %s", x, y, z, facing))
                    end
                end
            end
        end
        assert_true(changed_inside > 5000, "성이 실제로 그려져야 함 " .. facing)
    end
end

local function is_valid_index(ctx, key)
    return type(key) == "number" and key >= 1 and key <= ctx.area.volume
end

function tests.never_writes_outside_the_buffer()
    -- (1) 영역이 성의 범위와 정확히 같을 때, (2) 영역이 성보다 작아 일부가 잘릴 때
    local bounds = structures.castle_bounds(ORIGIN, 40, 25)
    local cases = {
        { bounds.minp, bounds.maxp },
        { { x = 0, y = 0, z = 0 }, { x = 30, y = 20, z = 30 } },
    }
    for index, area in ipairs(cases) do
        local ctx = build_castle("e", nil, area[1], area[2])
        for key in pairs(ctx.data) do
            assert_true(is_valid_index(ctx, key), "data 인덱스 범위 (사례 " .. index .. ")")
        end
        for key in pairs(ctx.param2) do
            assert_true(is_valid_index(ctx, key), "param2 인덱스 범위 (사례 " .. index .. ")")
        end
    end
end

function tests.gate_is_open_only_on_the_requested_side()
    local strips = {
        s = { x1 = 9, x2 = 30, z1 = 0, z2 = 2 },
        n = { x1 = 9, x2 = 30, z1 = 37, z2 = 39 },
        w = { x1 = 0, x2 = 2, z1 = 9, z2 = 30 },
        e = { x1 = 37, x2 = 39, z1 = 9, z2 = 30 },
    }
    for _, facing in ipairs(FACINGS) do
        local ctx = build_castle(facing)
        for side, strip in pairs(strips) do
            local open_cells = 0
            for x = strip.x1, strip.x2 do
                for z = strip.z1, strip.z2 do
                    if get(ctx, ORIGIN.x + x, ORIGIN.y, ORIGIN.z + z) == ids.air then
                        open_cells = open_cells + 1
                    end
                end
            end
            -- 성문 폭 5 x 벽 두께 3 = 15칸이 뚫려 있어야 하고, 다른 벽은 막혀 있어야 한다.
            assert_equal(open_cells, side == facing and 15 or 0, "성문 통로 칸 수 (성문 " .. facing .. ", 벽 " .. side .. ")")
        end
    end
end

function tests.gate_passage_has_headroom_and_arched_top()
    local ctx, _, details = build_castle("s")
    local layout = details.layout
    local center_x = ORIGIN.x + layout.gate_center
    for z = ORIGIN.z, ORIGIN.z + layout.wall_thickness - 1 do
        for y = ORIGIN.y, ORIGIN.y + layout.gate_height - 1 do
            assert_equal(get(ctx, center_x, y, z), ids.air, "성문 중앙 통로 y=" .. y)
        end
        assert_equal(get(ctx, center_x, ORIGIN.y + layout.gate_height, z), ids.stonebrick, "아치 위는 벽")
        -- 아치 윗줄 가장자리는 막혀 있다 (둥근 모양)
        assert_equal(get(ctx, center_x + layout.gate_half_width, ORIGIN.y + layout.gate_height - 1, z),
            ids.stonebrick, "아치 모서리는 벽")
    end
end

function tests.castle_is_a_rotation_of_the_standard_orientation()
    local base_ctx = build_castle("s")
    for _, facing in ipairs({ "w", "n", "e" }) do
        local turns = transform.facing_to_turns(facing)
        local ctx = build_castle(facing)
        for lx = 0, 39 do
            for lz = 0, 39 do
                local rx, rz = transform.rotate_cell(lx, lz, 40, turns) -- 기본 크기 40
                for y = ORIGIN.y - 1, ORIGIN.y + 24 do
                    local base_index = base_ctx.area:index(ORIGIN.x + lx, y, ORIGIN.z + lz)
                    local index = ctx.area:index(ORIGIN.x + rx, y, ORIGIN.z + rz)
                    local id = base_ctx.data[base_index]
                    assert_equal(ctx.data[index], id,
                        string.format("회전 일치: 로컬 (%d,%d,y=%d) 방향 %s", lx, lz, y, facing))
                    local base_p2, p2 = base_ctx.param2[base_index], ctx.param2[index]
                    local expected_p2 = base_p2
                    if id == ids.torch_wall then
                        expected_p2 = transform.rotate_wallmounted(base_p2, turns)
                    elseif id == ids.stair_stonebrick or id == ids.door_wood_bottom or id == ids.door_wood_top then
                        expected_p2 = transform.rotate_facedir(base_p2, turns)
                    end
                    assert_equal(p2, expected_p2,
                        string.format("param2 회전 일치: 로컬 (%d,%d,y=%d) 방향 %s", lx, lz, y, facing))
                end
            end
        end
    end
end

function tests.four_corner_towers_and_battlements_exist()
    local ctx, _, details = build_castle("s")
    local layout = details.layout
    local radius = layout.tower_radius
    local centers = {
        { radius, radius }, { layout.size - 1 - radius, radius },
        { radius, layout.size - 1 - radius }, { layout.size - 1 - radius, layout.size - 1 - radius },
    }
    for _, center in ipairs(centers) do
        local cx, cz = ORIGIN.x + center[1], ORIGIN.z + center[2]
        assert_equal(get(ctx, cx + radius, ORIGIN.y, cz), ids.stonebrick, "망루 벽")
        assert_equal(get(ctx, cx, ORIGIN.y + 1, cz), ids.air, "망루 내부는 비어 있음")
        assert_equal(get(ctx, cx, ORIGIN.y + layout.tower_top, cz), ids.stonebrick, "망루 지붕")
    end
    -- 외벽 네 모서리에 성가퀴 블록이 있다 (모서리는 항상 채워짐)
    for _, corner in ipairs({ { 0, 0 }, { 39, 0 }, { 0, 39 }, { 39, 39 } }) do
        assert_equal(get(ctx, ORIGIN.x + corner[1], ORIGIN.y + layout.wall_height, ORIGIN.z + corner[2]),
            ids.stonebrick, "외벽 모서리 성가퀴")
    end
    -- 성가퀴가 톱니 모양이다 (블록과 틈이 둘 다 있음)
    local merlons, gaps = 0, 0
    for x = 3, 36 do
        if get(ctx, ORIGIN.x + x, ORIGIN.y + layout.wall_height, ORIGIN.z) == ids.stonebrick then
            merlons = merlons + 1
        else
            gaps = gaps + 1
        end
    end
    assert_true(merlons > 5 and gaps > 5, "성가퀴는 블록과 틈이 번갈아 있어야 함")
end

function tests.glass_windows_exist_in_keep_and_towers()
    local ctx = build_castle("s")
    local glass = 0
    for i = 1, ctx.area.volume do
        if ctx.data[i] == ids.glass then
            glass = glass + 1
        end
    end
    -- 성채 3층 x 4면 x 2창 x (2x2) + 망루 4개 x 4면 x 2칸 = 96 + 32
    assert_equal(glass, 128, "유리창 노드 수")
end

function tests.torches_are_attached_to_walls()
    for _, facing in ipairs(FACINGS) do
        local ctx, _, details = build_castle(facing)
        assert_true(#details.torches >= 20, "횃불이 충분히 있어야 함 " .. facing)
        for _, torch in ipairs(details.torches) do
            local where = string.format("(%d,%d,%d) %s", torch.x, torch.y, torch.z, facing)
            assert_equal(get(ctx, torch.x, torch.y, torch.z), ids.torch_wall, "횃불 노드 " .. where)
            local index = ctx.area:index(torch.x, torch.y, torch.z)
            assert_equal(ctx.param2[index], torch.param2, "기록된 param2 " .. where)
            local direction = WALL_DIRECTION[torch.param2]
            assert_true(direction ~= nil, "수평 wallmounted 값이어야 함 " .. where)
            -- param2 가 가리키는 쪽 이웃이 단단한 벽이어야 횃불이 벽에 붙어 있는 것
            local wall_id = get(ctx, torch.x + direction[1], torch.y, torch.z + direction[2])
            assert_true(wall_id ~= nil and not walk.PASSABLE[wall_id], "횃불이 벽에 접함 " .. where)
        end
    end
end

function tests.door_and_entrance_stairs_face_the_right_way()
    for _, facing in ipairs(FACINGS) do
        local ctx, _, details = build_castle(facing)
        local x1, x2, z1, z2 = keep_world_box(details)
        local keep_center_x, keep_center_z = (x1 + x2) / 2, (z1 + z2) / 2

        -- 문: 아래/위 2칸, 문 평면이 벽과 나란해야 한다 (벽이 x 방향이면 facedir 짝수)
        local door = details.door
        assert_equal(get(ctx, door.x, door.y, door.z), ids.door_wood_bottom, "문 아래 " .. facing)
        assert_equal(get(ctx, door.x, door.y + 1, door.z), ids.door_wood_top, "문 위 " .. facing)
        local to_center_x, to_center_z = keep_center_x - door.x, keep_center_z - door.z
        local wall_runs_along_x = math.abs(to_center_z) > math.abs(to_center_x)
        assert_equal(door.param2 % 2 == 0, wall_runs_along_x, "문 평면이 벽과 나란함 " .. facing)
        assert_equal(get(ctx, door.x, door.y + 2, door.z), ids.stonebrick, "문 위는 벽 " .. facing)

        -- 앞 계단 노드: 성채 중심 쪽으로 올라가야 한다
        assert_equal(#details.entrance_stairs, 3, "계단 노드 3칸 " .. facing)
        for _, stair in ipairs(details.entrance_stairs) do
            assert_equal(get(ctx, stair.x, stair.y, stair.z), ids.stair_stonebrick, "계단 노드 " .. facing)
            local expected = expected_facedir(keep_center_x - stair.x, keep_center_z - stair.z)
            assert_equal(ctx.param2[ctx.area:index(stair.x, stair.y, stair.z)], expected,
                "계단이 성채 쪽으로 오름 " .. facing)
        end
    end
end

function tests.keep_roof_and_every_floor_are_reachable_on_foot_for_all_facings()
    for _, facing in ipairs(FACINGS) do
        local ctx, _, details = build_castle(facing)
        local layout = details.layout
        local visited = walk.reachable(ctx, outside_gate_start(details))
        for floor_index, slab_level in ipairs(layout.slab_y) do
            assert_true(reached_height_in_keep(visited, details, ORIGIN.y + slab_level + 1),
                string.format("%d층 바닥에 걸어서 도달 (성문 %s, 최고 도달 %s)", floor_index, facing,
                    walk.highest_reached(visited)))
        end
        assert_true(reached_height_in_keep(visited, details, ORIGIN.y + layout.roof_y + 1),
            "성채 지붕(3층 꼭대기)에 걸어서 도달 (성문 " .. facing .. ")")
    end
end

function tests.minimum_and_odd_sized_castles_are_walkable_to_the_roof()
    local area_max = { x = 79, y = 55, z = 79 }
    local cases = {
        { size = 32, height = 20, facing = "s" },
        { size = 33, height = 21, facing = "e" },
        { size = 41, height = 26, facing = "n" },
        { size = 64, height = 45, facing = "w" },
    }
    for _, case in ipairs(cases) do
        local opts = { size = case.size, height = case.height }
        local ctx, _, details = build_castle(case.facing, opts, AREA_MIN, area_max)
        local layout = details.layout
        local visited = walk.reachable(ctx, outside_gate_start(details))
        assert_true(reached_height_in_keep(visited, details, ORIGIN.y + layout.roof_y + 1),
            string.format("성채 지붕에 걸어서 도달 (size=%d, height=%d, 성문 %s, 최고 도달 %s)",
                case.size, case.height, case.facing, walk.highest_reached(visited)))
    end
end

function tests.walk_test_is_not_vacuous_removing_stairs_blocks_upper_floors()
    local ctx, _, details = build_castle("s")
    local layout = details.layout
    for _, step in ipairs(details.stair_steps) do
        ctx.data[ctx.area:index(step.x, step.y, step.z)] = ids.air
    end
    local visited = walk.reachable(ctx, outside_gate_start(details))
    assert_true(reached_height_in_keep(visited, details, ORIGIN.y + layout.slab_y[1] + 1), "1층은 여전히 도달")
    assert_true(not reached_height_in_keep(visited, details, ORIGIN.y + layout.slab_y[2] + 1),
        "계단이 없으면 2층에 못 감")
    assert_true(not reached_height_in_keep(visited, details, ORIGIN.y + layout.roof_y + 1),
        "계단이 없으면 지붕에 못 감")
end

function tests.walk_test_is_not_vacuous_closing_the_gate_blocks_everything()
    local ctx, _, details = build_castle("s")
    local layout = details.layout
    -- 성문 통로 한 겹을 막으면 성 안으로 들어갈 수 없어야 한다.
    helpers.assert_true(get(ctx, ORIGIN.x + layout.gate_center, ORIGIN.y, ORIGIN.z) == ids.air, "통로가 열려 있었음")
    for dx = -layout.gate_half_width, layout.gate_half_width do
        for y = ORIGIN.y, ORIGIN.y + layout.gate_height - 1 do
            ctx.data[ctx.area:index(ORIGIN.x + layout.gate_center + dx, y, ORIGIN.z + 1)] = ids.stonebrick
        end
    end
    local visited = walk.reachable(ctx, outside_gate_start(details))
    assert_true(not reached_height_in_keep(visited, details, ORIGIN.y + layout.slab_y[1] + 1),
        "성문이 막히면 성채에 못 감")
end

function tests.stair_steps_have_clear_headroom_through_every_floor()
    local ctx, _, details = build_castle("n")
    for _, step in ipairs(details.stair_steps) do
        -- 서 있는 머리 공간 2칸 + 점프로 다음 계단에 오를 때 필요한 1칸 = 위 3칸
        for rise = 1, 3 do
            assert_equal(get(ctx, step.x, step.y + rise, step.z), ids.air,
                string.format("계단 (%d,%d,%d) 위 %d칸", step.x, step.y, step.z, rise))
        end
    end
end

function tests.invalid_arguments_are_rejected_with_clear_errors()
    local ctx = helpers.new_ctx(AREA_MIN, AREA_MAX)
    helpers.assert_error(function() structures.castle(ctx, ORIGIN, { facing = "x" }) end, "잘못된 방향")
    helpers.assert_error(function() structures.castle(ctx, ORIGIN, { size = 31 }) end, "너무 작은 크기")
    helpers.assert_error(function() structures.castle(ctx, ORIGIN, { size = 129 }) end, "너무 큰 크기")
    helpers.assert_error(function() structures.castle(ctx, ORIGIN, { height = 19 }) end, "너무 낮은 높이")
    helpers.assert_error(function() structures.castle(ctx, ORIGIN, { size = 40.5 }) end, "정수가 아닌 크기")
    helpers.assert_error(function() structures.castle(ctx, ORIGIN, { height = "25" }) end, "숫자가 아닌 높이")
end

function tests.facing_accepts_uppercase_and_words()
    local ctx = helpers.new_ctx(AREA_MIN, AREA_MAX)
    local _, details = structures.castle(ctx, ORIGIN, { facing = "North" })
    assert_equal(details.turns, 2, "North -> 북 -> turns 2")
end

function tests.custom_size_and_height_are_respected()
    local ctx = helpers.new_ctx({ x = 0, y = 0, z = 0 }, { x = 99, y = 60, z = 99 })
    local bounds, details = structures.castle(ctx, { x = 5, y = 10, z = 5 }, { size = 64, height = 40, facing = "e" })
    assert_equal(bounds.maxp.x - bounds.minp.x + 1, 64, "가로 64")
    assert_equal(bounds.maxp.y - bounds.minp.y + 1, 41, "높이 40 + 바닥 판 1")
    assert_equal(details.layout.size, 64, "레이아웃 크기")
    assert_equal(details.layout.height, 40, "레이아웃 높이")
end

return tests
