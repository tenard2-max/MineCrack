-- placement.lua
-- 구조물을 어디에, 어떤 높이로 놓을지 정하는 순수 계산 모음 (게임 API 비의존).
--
--   * 플레이어 전방 배치 (M3): cardinal_from_yaw, footprint_ahead, gate_facing_toward_player
--   * 지면 보정 (M4, FR-5)   : ground_search_range, survey_bounds, level_site
--       성문 진입로(approach.lua)도 level_site 가 함께 계획하고 적용한다.
--       샘플링/판정/기초는 ground.lua 에 있고, 여기서는 "명령어가 쓰기 좋은 한 덩어리"로 조립한다.
--   * 결정적 배치 격자 (M4, FR-6): grid.lua 참고
--
-- 좌표 규약: origin.y 는 성의 발이 서는 높이이고 마당 바닥 판은 origin.y - 1 (structures.lua).

local import = type((...)) == "function" and (...) or require
local transform = import("transform")
local ground = import("ground")
local approach = import("approach")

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

--------------------------------------------------------------------------------
-- 지면 보정 (FR-5)
--------------------------------------------------------------------------------

--- 지면을 찾을 y 범위. y_guess(보통 플레이어 발 높이) 위아래로 max_slope + 여유 만큼.
-- 반환: y_min, y_max
function placement.ground_search_range(y_guess, max_slope)
    local reach = max_slope + ground.SEARCH_MARGIN
    return y_guess - reach, y_guess + reach
end

--- 지면 보정에 필요한 VoxelManip 읽기 영역 (성 자체의 범위 structures.castle_bounds 와 별개로 넓게 잡는다).
--   아래: 탐색 범위 바닥 (기초가 가장 깊어도 이보다 아래로 내려가지 않는다)
--   위  : 탐색 범위 꼭대기 + 성 높이 (기준 지면이 가장 높아도 성 꼭대기가 영역 안)
--   진입로: gate 를 주면 성문 방향으로 (진입로 최대 길이 + 1) 칸 더 넓힌다. (진입로와 도착 칸이 영역 안에 들어간다)
-- gate = nil | { facing, max_length }  (진입로를 안 쓰면 nil)
-- 반환: minp, maxp  (영역 크기 상한 검사는 호출한 쪽의 with_voxelmanip 이 한다)
function placement.survey_bounds(origin, size, height, max_slope, gate)
    local y_min, y_max = placement.ground_search_range(origin.y, max_slope)
    local minp = { x = origin.x, y = y_min, z = origin.z }
    local maxp = { x = origin.x + size - 1, y = y_max + height, z = origin.z + size - 1 }
    if gate then
        local out_dx, out_dz = transform.facing_to_dir(gate.facing)
        local reach = gate.max_length + 1
        if out_dx < 0 then minp.x = minp.x - reach end
        if out_dx > 0 then maxp.x = maxp.x + reach end
        if out_dz < 0 then minp.z = minp.z - reach end
        if out_dz > 0 then maxp.z = maxp.z + reach end
    end
    return minp, maxp
end

--- 지면을 샘플링해 성의 높이를 정하고 기초와 성문 진입로를 만든다. (한 번에 처리)
-- origin: footprint_ahead 가 준 값 (y 는 플레이어 발 높이 = 탐색 중심)
-- settings: { max_slope, max_water_ratio, reference,
--             approach = nil | { facing, gate_center, half_width, max_length } }  (ground.plan_site 참고)
--   settings.approach 가 있으면 성문 바깥 진입로를 함께 계획한다. (structures.castle_layout 의 gate_center,
--   gate_half_width 와 성문 방향 facing 을 넘긴다)
-- 반환 성공: site = { origin = {x, y, z}(보정된 y), plan = 계획, foundation_nodes, foundation_columns,
--                    approach = 진입로 계획(approach.plan 결과) | nil, approach_nodes = { stairs, filled, carved } | nil }
--      거부: nil, 사유(한국어). 거부하면 ctx 는 전혀 바뀌지 않는다. (계획을 모두 세운 뒤에 쓴다)
function placement.level_site(ctx, origin, size, classifier, settings)
    local footprint = { min_x = origin.x, min_z = origin.z, size = size }
    local y_min, y_max = placement.ground_search_range(origin.y, settings.max_slope)
    local survey = ground.survey(ctx, footprint, { min = y_min, max = y_max }, classifier)

    local plan, reason = ground.plan_site(survey, settings)
    if not plan then
        return nil, reason
    end

    -- 진입로는 기초를 쓰기 전에 계획만 세운다. 계획이 거부되면 아무것도 쓰지 않는다.
    local approach_plan
    local gate_settings = settings.approach
    if gate_settings then
        local gate = approach.gate_geometry(origin, size, gate_settings.facing, gate_settings.gate_center,
            gate_settings.half_width)
        local function ground_at(x, z)
            return ground.scan_column(ctx, x, z, y_min, y_max, classifier)
        end
        approach_plan, reason = approach.plan(gate, plan.origin_y - 1, ground_at, gate_settings.max_length)
        if not approach_plan then
            return nil, reason
        end
    end

    local nodes_filled, columns_filled = ground.apply_foundation(ctx, survey, plan, ctx.ids.cobble)
    local approach_nodes
    if approach_plan then
        approach_nodes = approach.apply(ctx, approach_plan, ctx.ids)
    end
    return {
        origin = { x = origin.x, y = plan.origin_y, z = origin.z },
        plan = plan,
        foundation_nodes = nodes_filled,
        foundation_columns = columns_filled,
        approach = approach_plan,
        approach_nodes = approach_nodes,
    }
end

return placement