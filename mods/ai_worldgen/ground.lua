-- ground.lua
-- 지면 높이 샘플링, 배치 가능 여부 판정, 기초(foundation) 채움 (요건서 FR-5).
-- 모두 ctx 버퍼({area, data, ids})만 다루는 순수 함수이다. (core.* 비의존, 단위 테스트 가능)
--
-- 용어
--   발자국(footprint) : { min_x, min_z, size } 정사각형. 구조물이 차지하는 (x, z) 열 모음
--   열(column)        : 발자국 안의 (x, z) 한 칸을 위아래로 훑는 선
--   지면 높이         : 열의 위에서부터 내려가다 처음 만나는 "지면 노드"의 y
--   기준 지면(ground_y): 열 높이들에서 정한 대표 높이. 성의 마당 바닥 판이 이 높이에 놓인다.
--
-- 좌표 규약은 structures.lua 와 같다: 마당 바닥 판 y = origin.y - 1, 발이 서는 높이 origin.y.
-- 따라서 origin.y = 기준 지면 + 1 이 되어, 바닥 판이 지면 최상단 층을 대체한다.

-- 다른 모듈에 의존하지 않는다. (그래서 import 가 필요 없다)

local ground = {}

local floor = math.floor
local max = math.max
local min = math.min

--------------------------------------------------------------------------------
-- 지면 노드 분류
--------------------------------------------------------------------------------

-- "지면 노드" 별칭 목록 (nodes.lua 의 별칭 표 기준).
--   포함: stone, dirt, grass, sand = 단단한 자연 지반. cobble = 이미 지은 구조물/기초의 바닥이므로
--         다시 샘플링해도 바닥으로 인정한다.
--   제외: air, water, lava = 비었거나 액체. planks/stonebrick/glass/torch/문/상자 등 = 인공물.
--         나무줄기, 나뭇잎, 눈, 식물은 별칭이 없으므로 자동으로 제외된다.
--         (성 영역에서 비워질 대상이므로 지면이 아니다)
-- 실제 게임에서는 별칭에 없는 자연 지반(자갈, 사암, 균사체 등)을 terrain.lua 가 노드 그룹으로 보충한다.
ground.GROUND_ALIASES = { "stone", "cobble", "dirt", "grass", "sand" }

-- 지면 탐색 범위 여유 (노드): 탐색 범위 = 기준 높이 위아래로 (max_slope + 이 값)
ground.SEARCH_MARGIN = 10

-- 기초 깊이 상한 = max_slope + 이 값. (기준을 "중앙값" 으로 잡으면 깊이는 max_slope 이하가 보장된다)
ground.FOUNDATION_MARGIN = 2

--- 별칭 표(ids)에서 분류기를 만든다.
-- extras = {
--   ignore_id  = 아직 불러오지 않은 노드의 id (core.CONTENT_IGNORE). 없으면 감지하지 않는다.
--   ground_ids = { id... } 추가 지면 노드 id,  water_ids, lava_ids = 추가 액체 id
-- }
-- 반환: { ground = {id->true}, water = {id->true}, lava = {id->true}, ignore_id = id|nil }
function ground.make_classifier(ids, extras)
    extras = extras or {}
    local classifier = { ground = {}, water = {}, lava = {}, ignore_id = extras.ignore_id }

    for _, alias in ipairs(ground.GROUND_ALIASES) do
        if ids[alias] ~= nil then
            classifier.ground[ids[alias]] = true
        end
    end
    if ids.water ~= nil then
        classifier.water[ids.water] = true
    end
    if ids.lava ~= nil then
        classifier.lava[ids.lava] = true
    end
    for _, id in ipairs(extras.ground_ids or {}) do
        classifier.ground[id] = true
    end
    for _, id in ipairs(extras.water_ids or {}) do
        classifier.water[id] = true
    end
    for _, id in ipairs(extras.lava_ids or {}) do
        classifier.lava[id] = true
    end

    -- 폴백으로 별칭이 공기 id 와 같아져도 공기는 절대 지면/액체가 아니다.
    if ids.air ~= nil then
        classifier.ground[ids.air] = nil
        classifier.water[ids.air] = nil
        classifier.lava[ids.air] = nil
    end
    -- 지면과 액체가 겹치면 액체가 우선이다.
    for id in pairs(classifier.water) do
        classifier.ground[id] = nil
    end
    for id in pairs(classifier.lava) do
        classifier.ground[id] = nil
    end
    return classifier
end

--------------------------------------------------------------------------------
-- 지면 높이 샘플링
--------------------------------------------------------------------------------

-- 열 하나를 위에서 아래로 훑는다.
-- 반환: 상태, 높이, 물을 지났는가, 용암을 지났는가
--   상태: "ok" | "ignored"(읽지 못함) | "not_found"(지반 없음) | "above_range"(탐색 범위 상단이 이미 지반)
local function scan_column(ctx, x, z, y_min, y_max, classifier)
    local area = ctx.area
    local lo, hi = area.MinEdge, area.MaxEdge
    -- 버퍼 밖은 읽지 못한 영역으로 본다.
    if x < lo.x or x > hi.x or z < lo.z or z > hi.z or y_min < lo.y or y_max > hi.y then
        return "ignored"
    end

    local data = ctx.data
    local ground_set, water_set, lava_set = classifier.ground, classifier.water, classifier.lava
    local ignore_id = classifier.ignore_id
    local ystride = area.ystride
    local index = area:index(x, y_max, z)
    local wet, lava = false, false

    for y = y_max, y_min, -1 do
        local id = data[index]
        if id == ignore_id then
            return "ignored"
        end
        if ground_set[id] then
            if y == y_max then
                return "above_range"
            end
            return "ok", y, wet, lava
        elseif water_set[id] then
            wet = true
        elseif lava_set[id] then
            lava = true
        end
        index = index - ystride
    end
    return "not_found", nil, wet, lava
end

--- 열 하나의 지면을 찾는다. (진입로 계획 등 발자국 밖 열을 읽을 때 쓰는 공개 버전)
-- 반환: 상태("ok"|"ignored"|"not_found"|"above_range"), 지면 y, 물 여부, 용암 여부
ground.scan_column = scan_column

--- 발자국 전체의 지면 높이를 샘플링한다.
-- footprint = { min_x, min_z, size }, y_range = { min, max }
-- 반환 survey = {
--   footprint, y_min, y_max,
--   heights  = { [열 번호] = 지면 높이 | false },  -- 열 번호 = (z - min_z) * size + (x - min_x) + 1
--   found    = 지반을 찾은 열들의 높이 목록,
--   counts   = { columns, not_found, ignored, above_range, wet, lava },
--   min_height, max_height (찾은 열이 없으면 nil)
-- }
function ground.survey(ctx, footprint, y_range, classifier)
    local survey = {
        footprint = footprint,
        y_min = y_range.min,
        y_max = y_range.max,
        heights = {},
        found = {},
        counts = { columns = 0, not_found = 0, ignored = 0, above_range = 0, wet = 0, lava = 0 },
    }
    local counts = survey.counts

    for dz = 0, footprint.size - 1 do
        for dx = 0, footprint.size - 1 do
            local status, height, wet, lava = scan_column(ctx, footprint.min_x + dx, footprint.min_z + dz,
                y_range.min, y_range.max, classifier)
            counts.columns = counts.columns + 1
            local column_number = dz * footprint.size + dx + 1
            if status == "ok" then
                survey.heights[column_number] = height
                survey.found[#survey.found + 1] = height
                if wet then
                    counts.wet = counts.wet + 1
                end
                if lava then
                    counts.lava = counts.lava + 1
                end
                survey.min_height = survey.min_height and min(survey.min_height, height) or height
                survey.max_height = survey.max_height and max(survey.max_height, height) or height
            else
                survey.heights[column_number] = false
                counts[status] = counts[status] + 1
                if lava then
                    counts.lava = counts.lava + 1
                end
            end
        end
    end
    return survey
end

--- 정수 목록의 중앙값. 개수가 짝수이면 작은 쪽(아래 중앙값)을 쓴다. (결정적, 부동소수 없음)
function ground.median(values)
    local sorted = {}
    for i, value in ipairs(values) do
        sorted[i] = value
    end
    table.sort(sorted)
    return sorted[floor((#sorted + 1) / 2)]
end

--------------------------------------------------------------------------------
-- 배치 가능 여부 판정
--------------------------------------------------------------------------------

--- 샘플 결과로 배치 계획을 세운다. 배치할 수 없으면 nil, 사유(한국어).
-- settings = { max_slope, max_water_ratio(0~1), reference("median"|"min") }
-- 거부 근거 (먼저 걸리는 것부터)
--   1. 읽지 못한 영역(ignore) : 불러오지 않은 지형 위에 지으면 나중에 생성되는 지형과 충돌한다.
--   2. 지반을 못 찾음 / 탐색 범위 상단 : 기준 높이를 정할 수 없다.
--   3. 용암 : 한 열이라도 있으면 거부. 용암은 흘러들거나 불이 번질 수 있어 위험하다.
--   4. 물 : 물속/물 위 지면 열 비율이 max_water_ratio 초과이면 거부. 호수 바닥에 성을 지으면 물이 다시 밀려든다.
--      기본 5% 는 해안선이 발자국 가장자리를 스치는 정도는 허용하는 값이다.
--   5. 경사 : 최고-최저가 max_slope 초과.
--   6. 기초 깊이 : 기준 지면 - 최저 높이 가 max_slope + FOUNDATION_MARGIN 초과 ("최저값" 기준에서는 항상 0).
function ground.plan_site(survey, settings)
    local counts = survey.counts
    local range_text = string.format("y=%d~%d", survey.y_min, survey.y_max)

    if counts.ignored > 0 then
        return nil, string.format(
            "아직 지형이 만들어지지 않았거나 읽을 수 없는 구역이 포함되어 있습니다 (%d/%d열). 잠시 후 다시 시도하세요",
            counts.ignored, counts.columns)
    end
    if counts.not_found > 0 then
        return nil, string.format(
            "발자국 %d/%d열에서 지반(돌/흙/풀/모래)을 찾지 못했습니다 (탐색 범위 %s). "
            .. "공중이거나 지면이 너무 낮습니다", counts.not_found, counts.columns, range_text)
    end
    if counts.above_range > 0 then
        return nil, string.format(
            "발자국 %d/%d열의 지면이 탐색 범위(%s) 위쪽 끝에 닿았습니다. 지형이 너무 높게 솟아 있거나 "
            .. "이미 지은 구조물(성 등) 위입니다",
            counts.above_range, counts.columns, range_text)
    end
    if counts.lava > 0 then
        return nil, string.format("용암이 있는 지형입니다 (%d열). 위험해서 성을 지을 수 없습니다", counts.lava)
    end

    local wet_ratio = counts.wet / counts.columns
    if wet_ratio > settings.max_water_ratio then
        return nil, string.format("물속이거나 물 위에 있는 지면이 %.0f%% (%d/%d열)로 허용치 %.0f%% 를 넘습니다",
            wet_ratio * 100, counts.wet, counts.columns, settings.max_water_ratio * 100)
    end

    local slope = survey.max_height - survey.min_height
    if slope > settings.max_slope then
        return nil, string.format("지면 높이 편차가 %d (최저 y=%d, 최고 y=%d)로 허용치 %d 를 넘습니다",
            slope, survey.min_height, survey.max_height, settings.max_slope)
    end

    local ground_y
    if settings.reference == "min" then
        ground_y = survey.min_height
    else
        ground_y = ground.median(survey.found)
    end
    local depth = ground_y - survey.min_height
    local depth_limit = settings.max_slope + ground.FOUNDATION_MARGIN
    if depth > depth_limit then
        return nil, string.format("기초를 %d칸 깊이로 채워야 해서 한도(%d칸)를 넘습니다", depth, depth_limit)
    end

    return {
        ground_y = ground_y,
        origin_y = ground_y + 1,
        min_height = survey.min_height,
        max_height = survey.max_height,
        slope = slope,
        foundation_depth = depth,
        wet_columns = counts.wet,
        columns = counts.columns,
        reference = settings.reference == "min" and "min" or "median",
    }
end

--------------------------------------------------------------------------------
-- 기초 (공중 부양 방지)
--------------------------------------------------------------------------------

--- 마당 바닥 판(plan.ground_y) 바로 아래부터 각 열의 실제 지면까지 비어 있는 칸을 단단한 노드로 채운다.
-- 지면보다 위(바닥 판보다 높은 땅, 나무, 바위)는 건드리지 않는다. 그 공간은 성이 발자국 위를 비워서 처리한다.
-- 발자국 바깥은 정리하지 않는다: 외벽이 두께 3의 단단한 벽이라 바깥의 흙/나뭇잎이 성 안으로 영향을 주지 않는다.
-- 반환: 채운 노드 수, 기초가 필요했던 열 수
function ground.apply_foundation(ctx, survey, plan, node_id)
    local footprint = survey.footprint
    local area = ctx.area
    local data = ctx.data
    local ystride = area.ystride
    local depth_limit = plan.foundation_depth
    local filled, columns_filled = 0, 0

    for dz = 0, footprint.size - 1 do
        for dx = 0, footprint.size - 1 do
            local height = survey.heights[dz * footprint.size + dx + 1]
            if not height then
                error("ground.apply_foundation: 지면을 찾지 못한 열이 있습니다 (plan_site 를 먼저 통과해야 합니다)")
            end
            local depth = plan.ground_y - height
            if depth > depth_limit then
                error("ground.apply_foundation: 기초 깊이가 계획을 넘었습니다")
            end
            -- 지면 높이(height)와 바닥 판(ground_y) 사이의 빈 칸 수 = depth - 1. 지면 노드 자체는 남겨 둔다.
            local gap = depth - 1
            if gap > 0 then
                local x, z = footprint.min_x + dx, footprint.min_z + dz
                local index = area:index(x, plan.ground_y - 1, z)
                for _ = 1, gap do
                    data[index] = node_id
                    index = index - ystride
                end
                filled = filled + gap
                columns_filled = columns_filled + 1
            end
        end
    end
    return filled, columns_filled
end

return ground
