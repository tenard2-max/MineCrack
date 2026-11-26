-- approach.lua
-- 성문 바깥 진입로 (M4 보완, ORD-016). 순수 함수 모음 (게임 API 비의존).
--
-- 문제: 지면 보정으로 마당 바닥(origin.y - 1)이 발자국 지면의 중앙값에 놓이면, 성문 바깥 땅은 그보다 훨씬 높거나
-- 낮을 수 있다. 단차가 크면 성문으로 걸어 들어갈 수 없다. 그래서 성문 축 방향으로 계단 진입로를 자동으로 만든다.
--
-- 규칙 (문서: DEC-028)
--   * 폭 = 성문 폭 + 양옆 1칸씩(= 7칸). 성문 중심 열을 기준으로 좌우 대칭.
--   * 성문 앞 첫 칸(d = 1)의 중심 열 지면과 마당 바닥 판의 단차가 FREE_STEP(1) 이하이면 진입로를 만들지 않는다.
--     (한 칸 오르기는 점프, 한 칸 내려가기는 그냥 걸어서 된다)
--   * 단차 부호로 방향을 한 번만 정한다. 계단은 칸마다 정확히 1칸씩 오르내린다. (경사 45도, 계단 노드)
--       "up"   (바깥 땅이 더 높음): 땅을 파낸 오르막 홈 -- 성문에서 바깥으로 나갈수록 높아진다.
--                 계단 칸 y = 바닥 판 + d,        높은 쪽 = 바깥
--       "down" (바깥 땅이 더 낮음): 쌓아 올린 내리막 -- 성문에서 바깥으로 나갈수록 낮아진다.
--                 계단 칸 y = 바닥 판 - d + 1,    높은 쪽 = 성문(안쪽)
--   * 길이 L 은 "다음 칸(d = L+1) 중심 열 지면 y 와 마지막 계단 칸 y 의 차 delta 가 ARRIVAL_MIN(-1) ~ ARRIVAL_MAX(0)" 인 첫 L.
--     (delta = 0: 지면이 계단 칸과 같은 높이라 높은 쪽 윗면과 딱 이어짐, -1: 반 칸 내려감. 어느 쪽이든 걸어서 오르내린다.)
--     그때까지의 모든 열이 지형을 따라 파이거나(머리 위 HEADROOM 칸까지 비움) 조약돌로 채워진다.
--     L 이 max_length 를 넘으면 거부한다. (경사가 급한 곳, 절벽, 구덩이 앞)
--   * 마지막 칸(d = L+1)은 "도착 칸": 지면은 그대로 두고 머리 위 HEADROOM 칸만 비운다.
--   * 용암, 읽을 수 없는 열, 지반을 못 찾은 열이 진입로 구간(폭 전체)에 있으면 거부한다.
--   * 진입로는 성이 놓이는 발자국 바깥에만 쓴다. 그래서 성 쪽(structures.castle)은 이 모듈을 모른다.
--
-- 좌표: 성문이 향하는 방향 facing 에서 바깥 방향 (out_dx, out_dz), 옆 방향 (side_dx, side_dz) = (-out_dz, out_dx).

local import = type((...)) == "function" and (...) or require
local geometry = import("geometry")
local transform = import("transform")

local approach = {}

approach.FREE_STEP = 1      -- 이 단차까지는 진입로가 필요 없다
approach.ARRIVAL_MIN = -1   -- 도착 지면 y - 마지막 계단 칸 y 의 허용 범위 (양방향으로 걸을 수 있어야 하므로 좁게 잡는다)
approach.ARRIVAL_MAX = 0
approach.HEADROOM = 4       -- 계단 위로 비우는 높이 (서 있기 2칸 + 점프 여유 2칸)
approach.WIDTH_MARGIN = 1   -- 성문 폭 양옆으로 더 넓히는 칸 수

--- 성문 기준 월드 좌표 계산.
-- origin: 발자국 최소 모서리, size: 한 변, facing: 성문 방향("n"|"e"|"s"|"w")
-- gate_center, half_width: structures.castle_layout 값 (표준 방향 로컬 기준)
-- 반환: { edge_x, edge_z = 발자국 가장자리의 성문 중심 칸, out_dx, out_dz, side_dx, side_dz, lane_radius }
function approach.gate_geometry(origin, size, facing, gate_center, half_width)
    local turns = transform.facing_to_turns(facing)
    local out_dx, out_dz = transform.facing_to_dir(facing)
    if not turns or not out_dx then
        error("approach.gate_geometry: facing 은 n/e/s/w 중 하나여야 합니다 (받은 값: " .. tostring(facing) .. ")")
    end
    local rx, rz = transform.rotate_cell(gate_center, 0, size, turns)
    return {
        edge_x = origin.x + rx,
        edge_z = origin.z + rz,
        out_dx = out_dx,
        out_dz = out_dz,
        side_dx = -out_dz,
        side_dz = out_dx,
        lane_radius = half_width + approach.WIDTH_MARGIN,
    }
end

--- 진입로 칸의 월드 좌표: 성문에서 바깥으로 d 칸, 옆으로 lateral 칸.
function approach.lane_cell(gate, d, lateral)
    return gate.edge_x + gate.out_dx * d + gate.side_dx * lateral,
        gate.edge_z + gate.out_dz * d + gate.side_dz * lateral
end

--- 진입로가 닿을 수 있는 x, z 범위 (VoxelManip 읽기 영역을 넓힐 때 쓴다). d = 1 ~ max_length + 1, 폭 전체.
-- 반환: min_x, max_x, min_z, max_z
function approach.lane_extent(gate, max_length)
    local min_x, max_x, min_z, max_z
    for _, d in ipairs({ 1, max_length + 1 }) do
        for _, lateral in ipairs({ -gate.lane_radius, gate.lane_radius }) do
            local x, z = approach.lane_cell(gate, d, lateral)
            min_x = min_x and math.min(min_x, x) or x
            max_x = max_x and math.max(max_x, x) or x
            min_z = min_z and math.min(min_z, z) or z
            max_z = max_z and math.max(max_z, z) or z
        end
    end
    return min_x, max_x, min_z, max_z
end

--------------------------------------------------------------------------------
-- 계획
--------------------------------------------------------------------------------

-- 열 하나를 읽을 수 없을 때의 사유 (상태: ground.survey 와 같은 값)
local function column_problem(status, d, lateral)
    local where = string.format("성문 앞 %d칸(옆 %d)", d, lateral)
    if status == "ignored" then
        return where .. ": 아직 지형이 만들어지지 않았거나 읽을 수 없는 구역입니다. 잠시 후 다시 시도하세요"
    elseif status == "not_found" then
        return where .. ": 진입로를 놓을 지반을 찾지 못했습니다 (낭떠러지이거나 지면이 너무 낮습니다)"
    end
    return where .. ": 지면이 탐색 범위 위쪽 끝에 닿았습니다 (진입로를 낼 수 없을 만큼 높은 지형)"
end

--- 진입로 계획. 맵은 읽기만 하고 바꾸지 않는다.
-- gate       : gate_geometry 결과
-- plate_y    : 마당 바닥 판 y (= origin.y - 1)
-- ground_at  : function(x, z) -> status, height, wet, lava  (ground.scan_column 과 같은 의미)
-- max_length : 진입로 길이 상한(칸)
-- 반환: plan | nil, 사유
--   plan = { needed = false, step = 단차 }   (진입로 불필요)
--        | { needed = true, direction = "up"|"down", length = L, step = 단차, cells = {...}, gate = gate,
--            plate_y = plate_y }
--   cells[i] = { x, z, d, height = 지면 y, stair_y = 계단 칸 y | nil(도착 칸), rise_dx, rise_dz }
function approach.plan(gate, plate_y, ground_at, max_length)
    local cache = {}
    local function column(d, lateral)
        local key = d * 1000 + lateral + 500
        local entry = cache[key]
        if not entry then
            local x, z = approach.lane_cell(gate, d, lateral)
            local status, height, wet, lava = ground_at(x, z)
            entry = { x = x, z = z, status = status, height = height, wet = wet, lava = lava }
            cache[key] = entry
        end
        return entry
    end

    local first = column(1, 0)
    if first.status ~= "ok" then
        return nil, column_problem(first.status, 1, 0)
    end
    local step = first.height - plate_y
    if math.abs(step) <= approach.FREE_STEP then
        return { needed = false, step = step }
    end

    local going_up = step > 0
    local length
    for candidate = 1, max_length do
        local stair_y = going_up and (plate_y + candidate) or (plate_y - candidate + 1)
        local next_column = column(candidate + 1, 0)
        if next_column.status ~= "ok" then
            return nil, column_problem(next_column.status, candidate + 1, 0)
        end
        local delta = next_column.height - stair_y
        if delta >= approach.ARRIVAL_MIN and delta <= approach.ARRIVAL_MAX then
            length = candidate
            break
        end
    end
    if not length then
        return nil, string.format("성문 앞 진입로가 %d칸을 넘게 필요합니다 (성문 앞 지면과 마당 바닥의 단차 %d, 길이 상한 %d칸)."
            .. " 다른 방향으로 짓거나 설정 approach_max_length 를 늘리세요", max_length, step, max_length)
    end

    local rise_dx, rise_dz = gate.out_dx, gate.out_dz
    if not going_up then
        rise_dx, rise_dz = -gate.out_dx, -gate.out_dz -- 내리막 계단은 높은 쪽이 성문(안쪽)
    end

    local cells = {}
    for d = 1, length + 1 do
        for lateral = -gate.lane_radius, gate.lane_radius do
            local entry = column(d, lateral)
            if entry.status ~= "ok" then
                return nil, column_problem(entry.status, d, lateral)
            end
            if entry.lava then
                return nil, string.format("성문 앞 %d칸(옆 %d)에 용암이 있어 진입로를 낼 수 없습니다", d, lateral)
            end
            local stair_y
            if d <= length then
                stair_y = going_up and (plate_y + d) or (plate_y - d + 1)
            end
            cells[#cells + 1] = { x = entry.x, z = entry.z, d = d, height = entry.height, stair_y = stair_y,
                rise_dx = rise_dx, rise_dz = rise_dz }
        end
    end
    return {
        needed = true,
        direction = going_up and "up" or "down",
        length = length,
        step = step,
        cells = cells,
        gate = gate,
        plate_y = plate_y,
    }
end

--------------------------------------------------------------------------------
-- 적용
--------------------------------------------------------------------------------

--- 계획대로 버퍼에 쓴다. 계획에 쓰이지 않은 칸은 건드리지 않는다.
-- ids 에 air, cobble, stair_stonebrick 이 필요하다.
-- 반환: { stairs = 계단 노드 수, filled = 채운 칸 수, carved = 비운 칸 수 }
function approach.apply(ctx, plan, ids)
    local result = { stairs = 0, filled = 0, carved = 0 }
    if not plan.needed then
        return result
    end
    local headroom = approach.HEADROOM
    for _, cell in ipairs(plan.cells) do
        local x, z = cell.x, cell.z
        if cell.stair_y then
            -- 지면이 계단 칸보다 낮으면 그 사이를 조약돌로 채운다 (공중에 뜬 계단 방지)
            for y = cell.height + 1, cell.stair_y - 1 do
                geometry.set_voxel(ctx, { x = x, y = y, z = z }, ids.cobble)
                result.filled = result.filled + 1
            end
            -- 계단 위: 머리 위 공간, 지면이 더 높으면 지면 높이까지 파낸다
            for y = cell.stair_y + 1, math.max(cell.stair_y + headroom, cell.height) do
                geometry.set_voxel(ctx, { x = x, y = y, z = z }, ids.air)
                result.carved = result.carved + 1
            end
            local facedir = transform.dir_to_facedir(cell.rise_dx, cell.rise_dz)
            geometry.set_voxel(ctx, { x = x, y = cell.stair_y, z = z }, ids.stair_stonebrick, facedir)
            result.stairs = result.stairs + 1
        else
            -- 도착 칸: 지면은 그대로, 머리 위만 비운다 (나무 줄기 등)
            for y = cell.height + 1, cell.height + headroom do
                geometry.set_voxel(ctx, { x = x, y = y, z = z }, ids.air)
                result.carved = result.carved + 1
            end
        end
    end
    return result
end

return approach
