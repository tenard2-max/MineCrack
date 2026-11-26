-- geometry.lua
-- 순수 3D 기하 헬퍼 모음 (FR-3).
--
-- 설계 원칙
--   * 게임/엔진 API에 의존하지 않는다. (core, vector 등 사용 금지)
--     ctx.area 는 VoxelArea 와 같은 인터페이스(MinEdge, MaxEdge, index)만 있으면 된다.
--   * 모든 함수는 ctx 버퍼에만 쓴다.
--       ctx = { area = VoxelArea, data = table, ids = table, rng = PcgRandom,
--               param2 = table|nil }
--   * 모든 쓰기는 영역(area) 경계 검사를 거친다. 영역 밖 좌표는 조용히 무시한다.
--   * 좌표는 소수가 들어와도 반올림해서 정수로 취급한다.
--   * p1, p2 의 대소 순서가 뒤집혀도 동작한다.
--   * 루프 안에서 vector 객체를 만들지 않는다.
--
-- 모든 그리기 함수는 "실제로 기록한 노드 수"를 반환한다.

local geometry = {}

local floor = math.floor
local max = math.max
local min = math.min
local cos = math.cos
local sin = math.sin

-- 반올림 (Lua 5.1 에는 math.round 가 없다)
local function round(value)
    return floor(value + 0.5)
end

-- p1, p2 를 정수 좌표로 바꾸고 min/max 순서로 정렬한다.
-- 반환: x1, y1, z1, x2, y2, z2 (항상 x1<=x2, y1<=y2, z1<=z2)
local function normalize_box(p1, p2)
    local x1, y1, z1 = round(p1.x), round(p1.y), round(p1.z)
    local x2, y2, z2 = round(p2.x), round(p2.y), round(p2.z)
    if x1 > x2 then x1, x2 = x2, x1 end
    if y1 > y2 then y1, y2 = y2, y1 end
    if z1 > z2 then z1, z2 = z2, z1 end
    return x1, y1, z1, x2, y2, z2
end
geometry.normalize_box = normalize_box

-- 영역 안에 (x, y, z) 가 들어있는지 검사한다. (정수 좌표 전용, 내부용)
local function contains(ctx, x, y, z)
    local lo, hi = ctx.area.MinEdge, ctx.area.MaxEdge
    return x >= lo.x and x <= hi.x
        and y >= lo.y and y <= hi.y
        and z >= lo.z and z <= hi.z
end

-- 공개 API: pos 는 {x=, y=, z=} 테이블이면 된다.
function geometry.in_area(ctx, pos)
    return contains(ctx, round(pos.x), round(pos.y), round(pos.z))
end

-- 박스를 영역 범위로 잘라낸다. 겹치는 부분이 없으면 nil 을 반환한다.
local function clip_box(ctx, x1, y1, z1, x2, y2, z2)
    local lo, hi = ctx.area.MinEdge, ctx.area.MaxEdge
    x1, y1, z1 = max(x1, lo.x), max(y1, lo.y), max(z1, lo.z)
    x2, y2, z2 = min(x2, hi.x), min(y2, hi.y), min(z2, hi.z)
    if x1 > x2 or y1 > y2 or z1 > z2 then
        return nil
    end
    return x1, y1, z1, x2, y2, z2
end

-- 노드 1개를 기록한다. 영역 밖이면 false.
-- param2 를 생략하면 0 으로 덮어써서, 이전 노드의 방향값이 남는 일을 막는다.
local function set_voxel(ctx, x, y, z, node_id, param2)
    if not contains(ctx, x, y, z) then
        return false
    end
    local index = ctx.area:index(x, y, z)
    ctx.data[index] = node_id
    if ctx.param2 then
        ctx.param2[index] = param2 or 0
    end
    return true
end
geometry.set_voxel = function(ctx, pos, node_id, param2)
    return set_voxel(ctx, round(pos.x), round(pos.y), round(pos.z), node_id, param2)
end

-- 공기 노드 id 를 가져온다. 없으면 설정 오류이므로 즉시 에러.
local function get_air_id(ctx)
    local air_id = ctx.ids and ctx.ids.air
    if not air_id then
        error("geometry: ctx.ids.air 가 필요합니다")
    end
    return air_id
end

-- 내부용: 정수 박스를 채운다. x 방향이 메모리상 연속이라 가장 안쪽 루프를 x 로 둔다.
local function fill_box_raw(ctx, x1, y1, z1, x2, y2, z2, node_id, param2)
    x1, y1, z1, x2, y2, z2 = clip_box(ctx, x1, y1, z1, x2, y2, z2)
    if not x1 then
        return 0
    end
    local data = ctx.data
    local param2_buffer = ctx.param2
    local param2_value = param2 or 0
    local area = ctx.area
    local width = x2 - x1
    for z = z1, z2 do
        for y = y1, y2 do
            local base = area:index(x1, y, z)
            for offset = 0, width do
                data[base + offset] = node_id
                if param2_buffer then
                    param2_buffer[base + offset] = param2_value
                end
            end
        end
    end
    return (x2 - x1 + 1) * (y2 - y1 + 1) * (z2 - z1 + 1)
end

--- 속이 찬 직육면체를 채운다.
function geometry.fill_box(ctx, p1, p2, node_id, param2)
    local x1, y1, z1, x2, y2, z2 = normalize_box(p1, p2)
    return fill_box_raw(ctx, x1, y1, z1, x2, y2, z2, node_id, param2)
end

--- 공기로 비운다 (던전, 침범한 나무/바위 제거용).
function geometry.carve_box(ctx, p1, p2)
    return geometry.fill_box(ctx, p1, p2, get_air_id(ctx))
end

--- 속이 빈 상자. 겉면은 wall_id, 바닥(최저 y)은 floor_id, 천장(최고 y)은 ceil_id.
-- floor_id / ceil_id 를 생략하면 wall_id 를 쓴다. ceil_id 에 ids.air 를 주면 뚜껑이 없다.
-- 내부는 공기로 비운다. 한 축이라도 길이가 2 이하이면 내부가 없으므로 전부 wall_id 로 찬다.
function geometry.fill_hollow_box(ctx, p1, p2, wall_id, floor_id, ceil_id)
    local x1, y1, z1, x2, y2, z2 = normalize_box(p1, p2)
    floor_id = floor_id or wall_id
    ceil_id = ceil_id or wall_id

    local written = fill_box_raw(ctx, x1, y1, z1, x2, y2, z2, wall_id)
    local has_interior = (x2 - x1) >= 2 and (y2 - y1) >= 2 and (z2 - z1) >= 2
    if has_interior then
        fill_box_raw(ctx, x1 + 1, y1 + 1, z1 + 1, x2 - 1, y2 - 1, z2 - 1, get_air_id(ctx))
    end
    if floor_id ~= wall_id then
        fill_box_raw(ctx, x1, y1, z1, x2, y1, z2, floor_id)
    end
    if ceil_id ~= wall_id then
        fill_box_raw(ctx, x1, y2, z1, x2, y2, z2, ceil_id)
    end
    return written
end

--- 성가퀴(톱니 모양 난간).
-- p1, p2 의 x/z 범위의 테두리를, 둘 중 높은 y 높이에 한 줄로 만든다.
-- step 노드 간격으로 "블록, 틈"을 번갈아 배치하고, 네 모서리는 항상 채운다.
-- 패턴은 각 변의 양 끝에서 대칭으로 센다. (가까운 끝으로부터의 거리 기준)
-- 그래서 구조물을 90도 돌려도 모양이 똑같다. (블루프린트 회전 일관성)
function geometry.battlements(ctx, p1, p2, node_id, step)
    local x1, _, z1, x2, y2, z2 = normalize_box(p1, p2)
    step = max(1, floor(step or 1))
    local period = step * 2
    local written = 0

    local function place(x, z)
        if set_voxel(ctx, x, y2, z, node_id) then
            written = written + 1
        end
    end

    -- x 방향 두 변 (모서리 포함)
    for x = x1, x2 do
        if min(x - x1, x2 - x) % period < step then
            place(x, z1)
            if z2 ~= z1 then place(x, z2) end
        end
    end
    -- z 방향 두 변 (모서리는 이미 처리했으므로 제외)
    for z = z1 + 1, z2 - 1 do
        if min(z - z1, z2 - z) % period < step then
            place(x1, z)
            if x2 ~= x1 then place(x2, z) end
        end
    end
    return written
end

--- 원통형 탑 꼭대기의 성가퀴.
-- center, radius 인 탑의 바깥 테두리 칸(cylinder_tower 의 벽과 같은 칸)에서,
-- (dx + dz) 가 짝수인 칸에만 블록을 놓아 체크무늬 톱니를 만든다.
-- 이 규칙은 90도 회전해도 같아서 블루프린트 회전과 잘 맞는다.
-- y 는 성가퀴를 놓을 높이(보통 탑 지붕 바로 위).
function geometry.cylinder_battlements(ctx, center, radius, y, node_id)
    local cx, cz = round(center.x), round(center.z)
    local cy = round(y)
    radius = max(1, round(radius))

    local outer_limit = radius * radius + radius
    local inner_radius = radius - 1
    local inner_limit = inner_radius >= 1 and (inner_radius * inner_radius + inner_radius) or -1

    local written = 0
    for dx = -radius, radius do
        for dz = -radius, radius do
            local distance_sq = dx * dx + dz * dz
            local on_ring = distance_sq <= outer_limit and distance_sq > inner_limit
            if on_ring and (dx + dz) % 2 == 0 and set_voxel(ctx, cx + dx, cy, cz + dz, node_id) then
                written = written + 1
            end
        end
    end
    return written
end

--- 나선 계단.
-- center 주위로 반지름 radius 의 원을 따라 y 가 1 오를 때마다 계단 블록 1개를 놓는다.
-- 연속한 두 계단은 가로 방향으로 항상 인접(8방향)하고 같은 칸에 겹치지 않아,
-- 점프 1번(1노드)으로 계속 올라갈 수 있다.
-- pillar_id 가 있으면 중심에 기둥을 세운다.
-- opts: { start_angle = 라디안(기본 0), clockwise = true|false(기본 false) }
-- 반환: 기록한 노드 수, 계단 좌표 목록 { {x=, y=, z=}, ... } (검증/테스트용)
function geometry.spiral_stair(ctx, center, radius, y0, y1, step_id, pillar_id, opts)
    opts = opts or {}
    local cx, cz = round(center.x), round(center.z)
    local ya, yb = round(y0), round(y1)
    if ya > yb then ya, yb = yb, ya end
    radius = max(1, round(radius))

    local written = 0
    if pillar_id then
        written = written + fill_box_raw(ctx, cx, ya, cz, cx, yb, cz, pillar_id)
    end

    -- 호의 길이가 약 1노드가 되도록 각도를 전진시킨다.
    local angle_step = (opts.clockwise and -1 or 1) / radius
    local angle = opts.start_angle or 0
    local previous_x, previous_z
    local steps = {}

    for y = ya, yb do
        local x, z
        -- 반올림 결과가 이전 칸과 같으면 한 칸 이동할 때까지 각도를 더 전진한다.
        for _ = 1, 64 do
            x = cx + round(radius * cos(angle))
            z = cz + round(radius * sin(angle))
            if x ~= previous_x or z ~= previous_z then
                break
            end
            angle = angle + angle_step
        end
        if set_voxel(ctx, x, y, z, step_id) then
            written = written + 1
        end
        steps[#steps + 1] = { x = x, y = y, z = z }
        previous_x, previous_z = x, z
        angle = angle + angle_step
    end
    return written, steps
end

--- 아치형 개구부(문, 통로) 모양을 채운다.
-- p1, p2: 아치가 들어갈 박스. axis 는 폭 방향("x" 또는 "z"), 다른 축은 벽의 두께(깊이)이다.
-- 모양: 아래쪽은 직사각형, 위쪽은 반원. node_id 에 ids.air 를 주면 벽을 뚫는 통로가 된다.
function geometry.arch(ctx, p1, p2, axis, node_id)
    if axis ~= "x" and axis ~= "z" then
        error("geometry.arch: axis 는 \"x\" 또는 \"z\" 여야 합니다")
    end
    local x1, y1, z1, x2, y2, z2 = normalize_box(p1, p2)
    local u1, u2, d1, d2
    if axis == "x" then
        u1, u2, d1, d2 = x1, x2, z1, z2
    else
        u1, u2, d1, d2 = z1, z2, x1, x2
    end

    local width = u2 - u1 + 1
    local half = (width - 1) / 2            -- 폭 중심에서 가장자리 노드 중심까지의 거리
    local center_u = (u1 + u2) / 2
    local center_y = y2 - half              -- 반원 중심의 높이
    local limit = (half + 0.5) * (half + 0.5)

    local written = 0
    for u = u1, u2 do
        local du = u - center_u
        for y = y1, y2 do
            local dy = y - center_y
            if y <= center_y or (du * du + dy * dy) <= limit then
                for d = d1, d2 do
                    local x, z
                    if axis == "x" then x, z = u, d else x, z = d, u end
                    if set_voxel(ctx, x, y, z, node_id) then
                        written = written + 1
                    end
                end
            end
        end
    end
    return written
end

--- 원통형 탑.
-- center 를 중심으로 반지름 radius, 높이 y0..y1 의 원통을 세운다.
-- radius >= 2 이면 속이 비고, radius == 1 이면 3x3 이 속까지 찬다.
-- opts: { floor_id = 바닥 노드, roof_id = 지붕(최상단) 노드, clear_inside = false 면 내부를 비우지 않음 }
function geometry.cylinder_tower(ctx, center, radius, y0, y1, wall_id, opts)
    opts = opts or {}
    local cx, cz = round(center.x), round(center.z)
    local ya, yb = round(y0), round(y1)
    if ya > yb then ya, yb = yb, ya end
    radius = max(1, round(radius))

    local outer_limit = radius * radius + radius
    local inner_radius = radius - 1
    local inner_limit = inner_radius >= 1 and (inner_radius * inner_radius + inner_radius) or -1
    local air_id = (opts.clear_inside ~= false) and get_air_id(ctx) or nil

    -- 원 단면을 한 번만 계산해 높이마다 재사용한다. (cells: {dx, dz, is_wall})
    local cells = {}
    for dx = -radius, radius do
        for dz = -radius, radius do
            local distance_sq = dx * dx + dz * dz
            if distance_sq <= outer_limit then
                cells[#cells + 1] = { dx, dz, distance_sq > inner_limit }
            end
        end
    end

    local written = 0
    for y = ya, yb do
        for i = 1, #cells do
            local cell = cells[i]
            local node_id
            if cell[3] then
                node_id = wall_id
            elseif y == ya and opts.floor_id then
                node_id = opts.floor_id
            elseif y == yb and opts.roof_id then
                node_id = opts.roof_id
            else
                node_id = air_id
            end
            if node_id and set_voxel(ctx, cx + cell[1], y, cz + cell[2], node_id) then
                written = written + 1
            end
        end
    end
    return written
end

--- 계단식 피라미드 지붕.
-- p1, p2 의 x/z 범위를 밑면으로, 둘 중 낮은 y 부터 한 층 올라갈 때마다 사방으로 1칸씩 줄인다.
-- 반환: 기록한 노드 수, 지붕 꼭대기 y
function geometry.pyramid_roof(ctx, p1, p2, node_id)
    local x1, y1, z1, x2, _, z2 = normalize_box(p1, p2)
    local written = 0
    local y = y1
    while x1 <= x2 and z1 <= z2 do
        written = written + fill_box_raw(ctx, x1, y, z1, x2, y, z2, node_id)
        x1, z1, x2, z2 = x1 + 1, z1 + 1, x2 - 1, z2 - 1
        y = y + 1
    end
    return written, y - 1
end

--- 구(공 모양)를 채운다. (/clear_area, 돔 등에 사용)
function geometry.fill_sphere(ctx, center, radius, node_id)
    local cx, cy, cz = round(center.x), round(center.y), round(center.z)
    radius = max(0, round(radius))
    local limit = (radius + 0.5) * (radius + 0.5)

    -- 영역과 겹치는 범위로 루프를 제한해 불필요한 계산을 줄인다.
    local x1, y1, z1, x2, y2, z2 = clip_box(ctx,
        cx - radius, cy - radius, cz - radius,
        cx + radius, cy + radius, cz + radius)
    if not x1 then
        return 0
    end

    local written = 0
    for z = z1, z2 do
        local dz = z - cz
        for y = y1, y2 do
            local dy = y - cy
            local rest = limit - dz * dz - dy * dy
            if rest >= 0 then
                for x = x1, x2 do
                    local dx = x - cx
                    if dx * dx <= rest and set_voxel(ctx, x, y, z, node_id) then
                        written = written + 1
                    end
                end
            end
        end
    end
    return written
end

return geometry
