-- structures.lua
-- 구조물 블루프린트 (FR-4 성곽). 현재는 castle 만 있고, 마을/던전(M6)은 여기에 이어서 추가한다.
--
-- 계층 원칙 (요건서 5.1)
--   * geometry, transform, nodes(ids) 만 사용한다. VoxelManip, 플레이어, core.* 를 모른다.
--   * 버퍼(ctx)에만 쓰고, 쓴 범위 {minp, maxp} 를 반환한다.
--
-- 좌표 규칙
--   * 블루프린트는 "표준 방향" 하나로만 작성한다: 성문이 남쪽(-z)을 바라보고, 로컬 좌표 (lx, lz) 는
--     발자국 안의 칸(0 ~ size-1), 높이 ly 는 origin.y 가 0 이다.
--   * 배치할 때 transform 으로 칸과 param2 를 함께 돌려 4방향을 만든다. (블루프린트를 4벌 만들지 않음)
--   * origin 은 발자국의 최소 모서리(x, z)이고 origin.y 는 "플레이어 발이 있는 높이"이다.
--     성의 마당 바닥 판은 origin.y - 1 이고, 성벽 같은 건물은 origin.y 부터 올라간다.
--
-- M3 의 한계: 지면 보정(경사, 공중 부양, 물/용암 회피)은 M4(placement)에서 한다.
--   지금은 origin.y - 1 이 평평한 지면이라고 가정하고, 발자국과 그 위 공간을 공기로 비운 뒤 짓는다.

local import = type((...)) == "function" and (...) or require
local geometry = import("geometry")
local transform = import("transform")

local structures = {}

local floor = math.floor
local max = math.max
local min = math.min

structures.CASTLE_MIN_SIZE = 32
structures.CASTLE_MAX_SIZE = 128
structures.CASTLE_MIN_HEIGHT = 20
structures.CASTLE_MAX_HEIGHT = 64
structures.CASTLE_DEFAULT_SIZE = 40
structures.CASTLE_DEFAULT_HEIGHT = 25

--------------------------------------------------------------------------------
-- 레이아웃: 성 크기(size)와 높이(height) 에서 모든 치수를 계산한다. (순수 함수, 테스트와 문서에서 공유)
--------------------------------------------------------------------------------

local function validate_castle_dimensions(size, height)
    if type(size) ~= "number" or size ~= floor(size)
        or size < structures.CASTLE_MIN_SIZE or size > structures.CASTLE_MAX_SIZE then
        error(string.format("structures.castle: size 는 %d~%d 의 정수여야 합니다 (받은 값: %s)",
            structures.CASTLE_MIN_SIZE, structures.CASTLE_MAX_SIZE, tostring(size)))
    end
    if type(height) ~= "number" or height ~= floor(height)
        or height < structures.CASTLE_MIN_HEIGHT or height > structures.CASTLE_MAX_HEIGHT then
        error(string.format("structures.castle: height 는 %d~%d 의 정수여야 합니다 (받은 값: %s)",
            structures.CASTLE_MIN_HEIGHT, structures.CASTLE_MAX_HEIGHT, tostring(height)))
    end
end

--- 성의 치수표. 모든 값은 표준 방향(성문이 남쪽) 로컬 좌표 기준이다.
function structures.castle_layout(size, height)
    validate_castle_dimensions(size, height)
    local layout = { size = size, height = height }

    -- 외벽(curtain wall)
    layout.wall_thickness = 3
    -- (비율은 부동소수점 오차를 피하려고 정수 곱셈 후 나눈다)
    layout.wall_height = max(8, floor(height * 2 / 5)) -- 벽 몸체 y = 0 ~ wall_height-1, 성가퀴는 wall_height

    -- 성문: 앞쪽(lz 가 작은 쪽) 벽 중앙, 폭 5
    layout.gate_center = floor(size / 2)
    layout.gate_half_width = 2
    layout.gate_height = min(7, layout.wall_height - 3)

    -- 코너 망루: 반지름 4 원통, 네 모서리
    layout.tower_radius = 4
    layout.tower_top = floor(height * 4 / 5)           -- 망루 지붕 높이, 성가퀴는 tower_top + 1

    -- 중앙 성채(keep): 성문 축에 맞춰 중앙에 놓는다. 벽 두께 2, 3층
    layout.keep_size = min(32, floor(size * 2 / 5))
    layout.keep_wall = 2
    layout.keep_start = layout.gate_center - floor(layout.keep_size / 2)
    layout.keep_end = layout.keep_start + layout.keep_size - 1
    layout.keep_center = layout.keep_start + floor(layout.keep_size / 2)

    -- 층 구조: 바닥 판(slab) 높이. 0 층 바닥은 y=0 (마당보다 1칸 높은 기단), 지붕은 roof_y
    layout.story_height = floor((height - 5) / 3)      -- 한 층의 빈 공간 높이
    layout.slab_y = {
        0,
        layout.story_height + 1,
        2 * layout.story_height + 2,
    }
    layout.roof_y = 3 * layout.story_height + 3

    layout.stair_radius = 3
    return layout
end

--- 성이 차지하는 전체 범위(바닥 판 포함). 쓰기 영역을 미리 잡을 때 쓴다.
function structures.castle_bounds(origin, size, height)
    validate_castle_dimensions(size, height)
    return {
        minp = { x = origin.x, y = origin.y - 1, z = origin.z },
        maxp = { x = origin.x + size - 1, y = origin.y + height - 1, z = origin.z + size - 1 },
    }
end

--------------------------------------------------------------------------------
-- 페인터: 로컬(표준 방향) 좌표로 그리면 월드 좌표와 param2 로 바꿔서 geometry 에 넘긴다.
--------------------------------------------------------------------------------

local function new_painter(ctx, origin, size, turns)
    local painter = {}
    local ids = ctx.ids

    -- 로컬 칸 -> 월드 칸
    local function to_world(lx, ly, lz)
        local rx, rz = transform.rotate_cell(lx, lz, size, turns)
        return { x = origin.x + rx, y = origin.y + ly, z = origin.z + rz }
    end
    painter.to_world = to_world

    --- 로컬 높이 -> 월드 높이
    function painter.world_y(ly)
        return origin.y + ly
    end

    function painter.box(x1, y1, z1, x2, y2, z2, node_id, param2)
        return geometry.fill_box(ctx, to_world(x1, y1, z1), to_world(x2, y2, z2), node_id, param2)
    end

    function painter.carve(x1, y1, z1, x2, y2, z2)
        return painter.box(x1, y1, z1, x2, y2, z2, ids.air)
    end

    function painter.set(x, y, z, node_id, param2)
        return geometry.set_voxel(ctx, to_world(x, y, z), node_id, param2)
    end

    --- 벽걸이 횃불: (wall_dx, wall_dz) 는 횃불에서 벽이 있는 쪽을 가리키는 로컬 방향이다.
    function painter.wall_torch(x, y, z, wall_dx, wall_dz)
        local world_dx, world_dz = transform.rotate_dir(wall_dx, wall_dz, turns)
        local param2 = transform.dir_to_wallmounted(world_dx, world_dz)
        painter.set(x, y, z, ids.torch_wall, param2)
        local position = to_world(x, y, z)
        position.param2 = param2
        return position
    end

    --- 계단 노드: (rise_dx, rise_dz) 는 계단이 올라가는(높은 쪽) 로컬 방향이다.
    function painter.stair_node(x, y, z, rise_dx, rise_dz)
        local world_dx, world_dz = transform.rotate_dir(rise_dx, rise_dz, turns)
        local param2 = transform.dir_to_facedir(world_dx, world_dz)
        painter.set(x, y, z, ids.stair_stonebrick, param2)
        local position = to_world(x, y, z)
        position.param2 = param2
        return position
    end

    --- 문(아래, 위 2칸): local_facedir 는 표준 방향에서의 facedir 이다.
    function painter.door(x, y, z, local_facedir)
        local param2 = transform.rotate_facedir(local_facedir, turns)
        painter.set(x, y, z, ids.door_wood_bottom, param2)
        painter.set(x, y + 1, z, ids.door_wood_top, param2)
        local position = to_world(x, y, z)
        position.param2 = param2
        return position
    end

    function painter.tower(cx, cz, radius, y0, y1, wall_id, options)
        return geometry.cylinder_tower(ctx, to_world(cx, y0, cz), radius, y0 + origin.y, y1 + origin.y,
            wall_id, options)
    end

    function painter.tower_battlements(cx, cz, radius, y, node_id)
        return geometry.cylinder_battlements(ctx, to_world(cx, y, cz), radius, origin.y + y, node_id)
    end

    --- 사각 테두리 성가퀴 (y 높이 한 줄)
    function painter.battlements(x1, z1, x2, z2, y, node_id)
        return geometry.battlements(ctx, to_world(x1, y, z1), to_world(x2, y, z2), node_id, 1)
    end

    --- 아치 모양 채우기. local_axis 는 폭 방향("x" | "z", 로컬 기준)
    function painter.arch(x1, y1, z1, x2, y2, z2, local_axis, node_id)
        local world_axis = local_axis
        if turns % 2 == 1 then
            world_axis = (local_axis == "x") and "z" or "x"
        end
        return geometry.arch(ctx, to_world(x1, y1, z1), to_world(x2, y2, z2), world_axis, node_id)
    end

    --- 나선 계단. start_angle 은 로컬 각도(+x 에서 +z 쪽으로 증가), 반환: 노드 수, 월드 계단 좌표 목록
    function painter.spiral(cx, cz, radius, y0, y1, step_id, pillar_id, start_angle)
        local world_center = to_world(cx, y0, cz)
        return geometry.spiral_stair(ctx, world_center, radius, origin.y + y0, origin.y + y1, step_id, pillar_id,
            { start_angle = transform.rotate_angle(start_angle, turns) })
    end

    return painter
end

--------------------------------------------------------------------------------
-- 성곽 블루프린트의 부분 단계들 (각각 하나의 책임)
--------------------------------------------------------------------------------

-- 1) 발자국과 그 위 공간을 비우고 마당 바닥 판을 깐다.
local function build_ground(painter, layout, ids)
    local last = layout.size - 1
    painter.carve(0, 0, 0, last, layout.height - 1, last)
    painter.box(0, -1, 0, last, -1, last, ids.cobble)
end

-- 2) 외벽 몸체, 마당 비우기, 성가퀴 (바깥 테두리와 마당 쪽 안쪽 테두리)
local function build_curtain_wall(painter, layout, ids)
    local last = layout.size - 1
    local thickness = layout.wall_thickness
    painter.box(0, 0, 0, last, layout.wall_height - 1, last, ids.stonebrick)
    painter.carve(thickness, 0, thickness, last - thickness, layout.wall_height, last - thickness)
    painter.battlements(0, 0, last, last, layout.wall_height, ids.stonebrick)
    painter.battlements(thickness - 1, thickness - 1, last - thickness + 1, last - thickness + 1,
        layout.wall_height, ids.stonebrick)
end

-- 3) 성문: 앞쪽 벽을 아치 모양으로 뚫는다 (문짝 없이 열린 통로).
local function build_gate(painter, layout, ids)
    local center, half = layout.gate_center, layout.gate_half_width
    painter.arch(center - half, 0, 0, center + half, layout.gate_height - 1, layout.wall_thickness - 1,
        "x", ids.air)
end

-- 4) 코너 망루 4개: 원통 + 지붕 + 성가퀴 + 사방 창
local function tower_centers(layout)
    local near = layout.tower_radius
    local far = layout.size - 1 - layout.tower_radius
    return { { near, near }, { far, near }, { near, far }, { far, far } }
end

local function build_towers(painter, layout, ids)
    local radius = layout.tower_radius
    local window_y = floor(layout.tower_top / 2)
    for _, center in ipairs(tower_centers(layout)) do
        local cx, cz = center[1], center[2]
        painter.tower(cx, cz, radius, 0, layout.tower_top, ids.stonebrick, { roof_id = ids.stonebrick })
        painter.tower_battlements(cx, cz, radius, layout.tower_top + 1, ids.stonebrick)
        -- 동서남북 4곳에 높이 2칸 유리창
        for _, offset in ipairs({ { radius, 0 }, { -radius, 0 }, { 0, radius }, { 0, -radius } }) do
            painter.box(cx + offset[1], window_y, cz + offset[2], cx + offset[1], window_y + 1, cz + offset[2],
                ids.glass)
        end
    end
end

-- 5) 성채 몸체: 두꺼운 벽, 층별 바닥 판, 지붕, 성가퀴
local function build_keep_body(painter, layout, ids)
    local first, last = layout.keep_start, layout.keep_end
    local inner_first = first + layout.keep_wall
    local inner_last = last - layout.keep_wall

    painter.box(first, 0, first, last, layout.roof_y, last, ids.stonebrick)           -- 속이 찬 덩어리
    painter.carve(inner_first, 1, inner_first, inner_last, layout.roof_y - 1, inner_last) -- 내부 비우기
    -- 2층, 3층 바닥 (0 층 바닥은 기단 y=0, 지붕은 roof_y 로 이미 만들어짐)
    painter.box(inner_first, layout.slab_y[2], inner_first, inner_last, layout.slab_y[2], inner_last, ids.planks)
    painter.box(inner_first, layout.slab_y[3], inner_first, inner_last, layout.slab_y[3], inner_last, ids.planks)
    painter.battlements(first, first, last, last, layout.roof_y + 1, ids.stonebrick)
end

-- 6) 내부 나선 계단 (기단 위 y=1 부터 지붕 y=roof_y 까지) 과 층 바닥에 뚫는 통과 구멍
-- 계단 위쪽 머리 공간이 필요한 칸만 바닥에서 정확히 비운다. (바닥이 거의 그대로 남음)
-- 계단 노드 y 에 선 플레이어는 한 칸 점프로 다음 계단에 오르므로, 천장은 노드 위 3칸까지 비어 있어야 한다.
-- 따라서 바닥 판(slab) 높이보다 1~3칸 아래에 있는 계단 위치의 판을 비운다.
-- 나선이 대각선으로 꺾이는 구간은 모서리 칸도 비어 있어야 머리가 걸리지 않으므로,
-- 바로 아래 두 단(slab-2, slab-1)은 상하좌우 이웃 칸까지 비운다. (계단 노드 자신은 지우지 않는다)
local STAIR_HOLE_NEIGHBORS = { { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local function step_key(x, y, z)
    return x .. "," .. y .. "," .. z
end

local function build_keep_stair(painter, ctx, layout, ids)
    local center = layout.keep_center
    local _, steps = painter.spiral(center, center, layout.stair_radius, 1, layout.roof_y,
        ids.planks, ids.stonebrick, 0.1)

    local step_cells = {}
    for _, step in ipairs(steps) do
        step_cells[step_key(step.x, step.y, step.z)] = true
    end
    -- 성채 내부(벽 안쪽) 범위를 월드 좌표로 구해, 구멍이 벽을 갉아먹지 않게 한다.
    local inner_a = painter.to_world(layout.keep_start + layout.keep_wall, 0, layout.keep_start + layout.keep_wall)
    local inner_b = painter.to_world(layout.keep_end - layout.keep_wall, 0, layout.keep_end - layout.keep_wall)
    local min_x, max_x = min(inner_a.x, inner_b.x), max(inner_a.x, inner_b.x)
    local min_z, max_z = min(inner_a.z, inner_b.z), max(inner_a.z, inner_b.z)

    local slab_levels = { layout.slab_y[2], layout.slab_y[3], layout.roof_y }
    for _, slab_level in ipairs(slab_levels) do
        local world_y = painter.world_y(slab_level)
        for _, step in ipairs(steps) do
            local below = world_y - step.y -- 1, 2, 3 이면 이 계단 위 천장이 바닥 판
            if below >= 1 and below <= 3 then
                for _, delta in ipairs(STAIR_HOLE_NEIGHBORS) do
                    local x, z = step.x + delta[1], step.z + delta[2]
                    local is_center_cell = delta[1] == 0 and delta[2] == 0
                    local widen = is_center_cell or below <= 2
                    local inside_keep = x >= min_x and x <= max_x and z >= min_z and z <= max_z
                    if widen and inside_keep and not step_cells[step_key(x, world_y, z)] then
                        geometry.set_voxel(ctx, { x = x, y = world_y, z = z }, ids.air)
                    end
                end
            end
        end
    end
    return steps
end

-- 7) 성채 출입구: 문 1개, 앞 계단 노드 3칸(기단까지 오르는 단), 양옆 횃불
local function build_keep_entrance(painter, layout)
    local first = layout.keep_start
    local center = layout.gate_center
    painter.carve(center, 1, first + 1, center, 2, first + 1)              -- 안쪽 벽 층 통로
    local door = painter.door(center, 1, first, 0)
    local stairs = {}
    for offset = -1, 1 do
        stairs[#stairs + 1] = painter.stair_node(center + offset, 0, first - 1, 0, 1) -- 성채(+lz) 쪽으로 오름
    end
    local torches = {
        painter.wall_torch(center - 2, 2, first - 1, 0, 1),                -- 벽(성채)은 +lz 쪽
        painter.wall_torch(center + 2, 2, first - 1, 0, 1),
    }
    return door, stairs, torches
end

-- 8) 성채 내부 창과 횃불 (층마다)
local function build_keep_interior(painter, layout, ids)
    local first, last = layout.keep_start, layout.keep_end
    local inner_first = first + layout.keep_wall
    local inner_last = last - layout.keep_wall
    local center = layout.keep_center
    local torches = {}

    for _, slab_level in ipairs(layout.slab_y) do
        local window_y = slab_level + 3
        for _, side in ipairs({ -4, 4 }) do
            painter.box(center + side, window_y, first, center + side, window_y + 1, first + 1, ids.glass) -- 앞
            painter.box(center + side, window_y, last - 1, center + side, window_y + 1, last, ids.glass)   -- 뒤
            painter.box(first, window_y, center + side, first + 1, window_y + 1, center + side, ids.glass) -- 왼
            painter.box(last - 1, window_y, center + side, last, window_y + 1, center + side, ids.glass)   -- 오른
        end
        local torch_y = slab_level + 3
        torches[#torches + 1] = painter.wall_torch(center + 2, torch_y, inner_first, 0, -1)
        torches[#torches + 1] = painter.wall_torch(center - 2, torch_y, inner_last, 0, 1)
        torches[#torches + 1] = painter.wall_torch(inner_first, torch_y, center - 2, -1, 0)
        torches[#torches + 1] = painter.wall_torch(inner_last, torch_y, center + 2, 1, 0)
    end
    return torches
end

-- 9) 성문 옆과 마당 쪽 외벽 안면의 횃불
local function build_courtyard_torches(painter, layout)
    local thickness = layout.wall_thickness
    local last = layout.size - 1
    local torches = {}
    local torch_y = 4
    -- 성문 양옆 (마당 쪽 벽면)
    torches[#torches + 1] = painter.wall_torch(layout.gate_center - layout.gate_half_width - 1, torch_y,
        thickness, 0, -1)
    torches[#torches + 1] = painter.wall_torch(layout.gate_center + layout.gate_half_width + 1, torch_y,
        thickness, 0, -1)
    -- 네 벽 안면에 두 개씩 (30%, 70% 지점)
    for _, tenths in ipairs({ 3, 7 }) do
        local at = floor(layout.size * tenths / 10)
        torches[#torches + 1] = painter.wall_torch(at, torch_y, thickness, 0, -1)
        torches[#torches + 1] = painter.wall_torch(at, torch_y, last - thickness, 0, 1)
        torches[#torches + 1] = painter.wall_torch(thickness, torch_y, at, -1, 0)
        torches[#torches + 1] = painter.wall_torch(last - thickness, torch_y, at, 1, 0)
    end
    return torches
end

--------------------------------------------------------------------------------
-- 공개 API
--------------------------------------------------------------------------------

--- 중세 성곽을 버퍼에 짓는다. (FR-4)
-- ctx    : { area, data, param2, ids, rng }  (ids 에 필요한 별칭은 nodes.lua 참고)
-- origin : 발자국 최소 모서리 x, z 와 발 높이 y (정수 좌표)
-- opts   : { facing = "n"|"e"|"s"|"w" (성문이 향하는 방향, 기본 "s"),
--            size = 32~128 (기본 40), height = 20~64 (기본 25) }
-- 반환   : bounds = { minp, maxp } (바닥 판 포함 전체 범위, 이 범위 밖에는 아무것도 쓰지 않음),
--          details = { layout, turns, stair_steps, torches, door, entrance_stairs } (검증/문서용)
function structures.castle(ctx, origin, opts)
    opts = opts or {}
    local size = opts.size or structures.CASTLE_DEFAULT_SIZE
    local height = opts.height or structures.CASTLE_DEFAULT_HEIGHT
    local facing = opts.facing or "s"
    local turns = transform.facing_to_turns(facing)
    if not turns then
        error("structures.castle: facing 은 n/e/s/w 중 하나여야 합니다 (받은 값: " .. tostring(facing) .. ")")
    end

    local layout = structures.castle_layout(size, height)
    local ids = ctx.ids
    local painter = new_painter(ctx, origin, size, turns)

    build_ground(painter, layout, ids)
    build_curtain_wall(painter, layout, ids)
    build_gate(painter, layout, ids)
    build_towers(painter, layout, ids)
    build_keep_body(painter, layout, ids)
    local stair_steps = build_keep_stair(painter, ctx, layout, ids)
    local door, entrance_stairs, entrance_torches = build_keep_entrance(painter, layout)
    local torches = build_courtyard_torches(painter, layout)
    for _, torch in ipairs(entrance_torches) do torches[#torches + 1] = torch end
    for _, torch in ipairs(build_keep_interior(painter, layout, ids)) do torches[#torches + 1] = torch end

    local bounds = structures.castle_bounds(origin, size, height)
    return bounds, {
        layout = layout,
        turns = turns,
        stair_steps = stair_steps,
        torches = torches,
        door = door,
        entrance_stairs = entrance_stairs,
    }
end

return structures
