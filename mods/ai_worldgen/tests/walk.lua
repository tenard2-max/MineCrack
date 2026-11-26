-- tests/walk.lua
-- 테스트용 "걸어서 갈 수 있는가" 검사기 (BFS). 복셀 버퍼(ctx)만 보고 플레이어 이동을 흉내 낸다.
-- 규칙: 서 있으려면 발밑이 단단하고 발/머리 2칸이 비어 있어야 한다.
--       한 칸 오르기는 점프(머리 위 3칸째까지 비어야 함), 내려가기는 3칸까지, 대각선 이동은 모서리 한쪽이 열려 있어야 한다.

local helpers = require("helpers")

local ids = helpers.ids
local get = helpers.get
local assert_true = helpers.assert_true

local walk = {}

-- 플레이어가 지나갈 수 있는 노드 (문은 닫혀 있어도 손으로 열 수 있다고 본다)
local PASSABLE = {
    [ids.air] = true,
    [ids.torch_wall] = true,
    [ids.door_wood_bottom] = true,
    [ids.door_wood_top] = true,
}
walk.PASSABLE = PASSABLE

local function is_passable(ctx, x, y, z)
    local id = get(ctx, x, y, z)
    return id ~= nil and PASSABLE[id] == true
end

local function is_solid(ctx, x, y, z)
    local id = get(ctx, x, y, z)
    return id ~= nil and not PASSABLE[id]
end

-- 발이 (x, y, z) 칸에 있고, 발밑이 단단하며, 머리까지 2칸이 비어 있어야 설 수 있다.
local function can_stand(ctx, x, y, z)
    return is_passable(ctx, x, y, z) and is_passable(ctx, x, y + 1, z) and is_solid(ctx, x, y - 1, z)
end

local function column_passable(ctx, x, z, y_from, y_to)
    for y = y_from, y_to do
        if not is_passable(ctx, x, y, z) then
            return false
        end
    end
    return true
end

local NEIGHBORS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

-- start 에서 걸어서(점프 1칸 오르기, 3칸까지 내려오기) 갈 수 있는 모든 서 있는 칸을 모은다.
-- 반환: visited[key] = {x, y, z}
local function walk_reachable(ctx, start)
    local lo, hi = ctx.area.MinEdge, ctx.area.MaxEdge
    local width, depth = hi.x - lo.x + 1, hi.z - lo.z + 1
    local function key_of(x, y, z)
        return ((y - lo.y) * depth + (z - lo.z)) * width + (x - lo.x)
    end

    assert_true(can_stand(ctx, start.x, start.y, start.z), "출발 위치에 서 있을 수 있어야 함")
    local visited = { [key_of(start.x, start.y, start.z)] = start }
    local queue, head = { start }, 1
    while head <= #queue do
        local current = queue[head]
        head = head + 1
        local x, y, z = current.x, current.y, current.z
        for _, delta in ipairs(NEIGHBORS) do
            local nx, nz = x + delta[1], z + delta[2]
            for ny = y + 1, y - 3, -1 do
                if can_stand(ctx, nx, ny, nz) then
                    local clear = true
                    if ny > y then
                        clear = is_passable(ctx, x, y + 2, z)            -- 점프 머리 공간
                    elseif ny < y then
                        clear = column_passable(ctx, nx, nz, ny, y + 1)   -- 떨어지는 길
                    end
                    if clear and delta[1] ~= 0 and delta[2] ~= 0 then
                        -- 대각선 이동: 모서리 두 칸 중 최소 하나는 지나갈 수 있어야 함
                        local top = math.max(y, ny)
                        clear = column_passable(ctx, nx, z, top, top + 1)
                            or column_passable(ctx, x, nz, top, top + 1)
                    end
                    if clear then
                        local key = key_of(nx, ny, nz)
                        if not visited[key] then
                            local cell = { x = nx, y = ny, z = nz }
                            visited[key] = cell
                            queue[#queue + 1] = cell
                        end
                        break
                    end
                end
            end
        end
    end
    return visited
end

-- 진단용: 걸어서 도달한 가장 높은 발 높이와 그 위치
local function highest_reached(visited)
    local best
    for _, cell in pairs(visited) do
        if not best or cell.y > best.y then
            best = cell
        end
    end
    return best and string.format("(%d,%d,%d)", best.x, best.y, best.z) or "없음"
end

--- start 에서 걸어서 갈 수 있는 모든 칸. 반환: visited[key] = {x=, y=(발 높이), z=}
walk.reachable = walk_reachable

--- 진단 메시지용: 가장 높이 도달한 칸 문자열
walk.highest_reached = highest_reached

return walk

