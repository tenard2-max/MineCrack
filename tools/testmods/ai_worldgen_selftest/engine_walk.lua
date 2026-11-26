-- ai_worldgen_selftest: 엔진 맵에서 "걸어서 갈 수 있는가" 검사 (개발 전용)
-- tests/walk.lua(단위 테스트용 BFS)와 같은 규칙을 core.get_node 로 구현한 것이다.
--   서 있으려면 발밑이 단단하고 발/머리 2칸이 비어 있어야 한다.
--   한 칸 오르기는 점프(머리 위 3칸째까지 비어야 함), 내려가기는 3칸까지, 대각선은 모서리 한쪽이 열려 있어야 한다.
-- 지나갈 수 있는 노드: walkable = false 인 노드와 문. 아직 불러오지 않은 노드는 막힌 것으로 본다.

local engine_walk = {}

local NEIGHBORS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
local MAX_VISITED = 80000 -- 탐색 상한 (무한 탐색 방지)

local function passable(x, y, z)
    local name = core.get_node({ x = x, y = y, z = z }).name
    local definition = core.registered_nodes[name]
    return definition ~= nil and (definition.walkable == false or name:find("^mcl_doors:") ~= nil)
end

local function solid(x, y, z)
    local name = core.get_node({ x = x, y = y, z = z }).name
    local definition = core.registered_nodes[name]
    return definition ~= nil and definition.walkable ~= false and name:find("^mcl_doors:") == nil
end

local function can_stand(x, y, z)
    return passable(x, y, z) and passable(x, y + 1, z) and solid(x, y - 1, z)
end

local function column_passable(x, z, y_from, y_to)
    for y = y_from, y_to do
        if not passable(x, y, z) then
            return false
        end
    end
    return true
end

--- start({x,y,z} 발 위치)에서 goal 칸에 걸어서 도달하는가. box = { min_x, max_x, min_z, max_z } 안에서만 탐색한다.
-- 반환: true | false, 도달한 칸 수
function engine_walk.can_reach(start, goal, box)
    if not can_stand(start.x, start.y, start.z) then
        return false, 0
    end
    local function key_of(x, y, z)
        return x .. "," .. y .. "," .. z
    end
    local visited = { [key_of(start.x, start.y, start.z)] = true }
    local queue, head, count = { start }, 1, 1
    while head <= #queue and count < MAX_VISITED do
        local current = queue[head]
        head = head + 1
        local x, y, z = current.x, current.y, current.z
        if x == goal.x and y == goal.y and z == goal.z then
            return true, count
        end
        for _, delta in ipairs(NEIGHBORS) do
            local nx, nz = x + delta[1], z + delta[2]
            if nx >= box.min_x and nx <= box.max_x and nz >= box.min_z and nz <= box.max_z then
                for ny = y + 1, y - 3, -1 do
                    if can_stand(nx, ny, nz) then
                        local clear = true
                        if ny > y then
                            clear = passable(x, y + 2, z)
                        elseif ny < y then
                            clear = column_passable(nx, nz, ny, y + 1)
                        end
                        if clear and delta[1] ~= 0 and delta[2] ~= 0 then
                            local top = math.max(y, ny)
                            clear = column_passable(nx, z, top, top + 1) or column_passable(x, nz, top, top + 1)
                        end
                        if clear then
                            local key = key_of(nx, ny, nz)
                            if not visited[key] then
                                visited[key] = true
                                count = count + 1
                                queue[#queue + 1] = { x = nx, y = ny, z = nz }
                            end
                            break
                        end
                    end
                end
            end
        end
    end
    return false, count
end

return engine_walk
