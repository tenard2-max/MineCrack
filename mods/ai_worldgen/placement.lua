-- placement.lua
-- 구조물을 어디에 놓을지 정하는 순수 계산 모음 (게임 API 비의존).
--
-- 현재(M3)는 "플레이어 전방 배치" 계산만 있다. 지면 높이 보정, 경사 검사, 청크 경계 처리는
-- M4(FR-5, FR-6)에서 이 파일에 이어서 추가한다. 그 전까지는 y 를 플레이어 발 높이로 둔
-- 평지 가정이며, 이 한계는 README 와 DOCS 에 명시되어 있다.

local import = type((...)) == "function" and (...) or require
local transform = import("transform")

local placement = {}

--- 플레이어의 시선 방향(수평)을 동서남북 중 가장 가까운 방향 하나로 맞춘다.
-- yaw: core 의 player:get_look_horizontal() 값(라디안, 0 이면 +z 를 봄, 반시계 방향 증가)
-- 반환: 방향 문자("n"|"e"|"s"|"w"), dx, dz
function placement.cardinal_from_yaw(yaw)
    local look_dx = -math.sin(yaw)
    local look_dz = math.cos(yaw)
    local facing = transform.dir_to_facing(look_dx, look_dz)
    local dx, dz = transform.facing_to_dir(facing)
    return facing, dx, dz
end

--- 플레이어 전방에 한 변 size 인 정사각 발자국을 놓는다.
-- 발자국에서 플레이어에게 가장 가까운 변이 정확히 distance 칸 앞에 오고,
-- 좌우로는 플레이어를 중심으로 맞춘다.
-- player_pos: {x, y, z} 정수 칸 (y 는 발이 있는 칸)
-- forward_dx, forward_dz: 전방 단위 방향 (둘 중 하나만 +-1, 나머지는 0)
-- 반환: origin = {x, y, z} (발자국 최소 모서리 x, z 와 발 높이 y)
function placement.footprint_ahead(player_pos, forward_dx, forward_dz, size, distance)
    local near_edge = distance
    local far_edge = distance + size - 1
    local side_offset = math.floor(size / 2)

    local min_x, min_z
    if forward_dx ~= 0 then
        -- 앞뒤가 x 축, 좌우가 z 축
        local first = player_pos.x + forward_dx * near_edge
        local last = player_pos.x + forward_dx * far_edge
        min_x = math.min(first, last)
        min_z = player_pos.z - side_offset
    else
        local first = player_pos.z + forward_dz * near_edge
        local last = player_pos.z + forward_dz * far_edge
        min_z = math.min(first, last)
        min_x = player_pos.x - side_offset
    end
    return { x = min_x, y = player_pos.y, z = min_z }
end

--- 성문이 플레이어를 향하게 하려면 문이 바라볼 방향은 "플레이어가 보는 방향의 반대"이다.
function placement.gate_facing_toward_player(forward_facing)
    local dx, dz = transform.facing_to_dir(forward_facing)
    return transform.dir_to_facing(-dx, -dz)
end

return placement
