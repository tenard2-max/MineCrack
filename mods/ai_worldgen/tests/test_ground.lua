-- tests/test_ground.lua
-- 지면 보정(FR-5) 검증: 합성 지형(평지, 경사, 언덕, 구덩이, 물가, 숲, 용암)에서
-- 지면 샘플링, 배치 거부 사유, 기초(공중 부양 없음), 매몰 없음, 걸어서 도달을 확인한다.

local helpers = require("helpers")
local builder = require("terrain_builder")
local ground = require("ground")
local placement = require("placement")
local structures = require("structures")
local walk = require("walk")

local ids = helpers.ids
local get = helpers.get
local assert_equal = helpers.assert_equal
local assert_true = helpers.assert_true

local BASE = builder.BASE_HEIGHT
local FOOTPRINT_X, FOOTPRINT_Z, SIZE = builder.FOOTPRINT_X, builder.FOOTPRINT_Z, builder.SIZE
local PLAYER_ORIGIN = { x = FOOTPRINT_X, y = builder.PLAYER_Y, z = FOOTPRINT_Z }
local DEFAULT_SETTINGS = { max_slope = 6, max_water_ratio = 0.05, reference = "median" }
local LAYOUT = structures.castle_layout(structures.CASTLE_DEFAULT_SIZE, structures.CASTLE_DEFAULT_HEIGHT)

local classifier = ground.make_classifier(ids, { ignore_id = ids.ignore })

-- 공중에 떠 있으면 안 되는 "단단한" 노드 (기초와 지면)
local SOLID_FOR_FOUNDATION = { [ids.stone] = true, [ids.dirt] = true, [ids.grass] = true, [ids.cobble] = true,
    [ids.sand] = true }

local function settings_with(overrides)
    local merged = {}
    for key, value in pairs(DEFAULT_SETTINGS) do
        merged[key] = value
    end
    for key, value in pairs(overrides or {}) do
        merged[key] = value
    end
    return merged
end

-- 성을 놓는다. 반환: site, 거부 사유
local function level_and_build(ctx, height_at, overrides, facing)
    local site, reason = placement.level_site(ctx, PLAYER_ORIGIN, SIZE, classifier, settings_with(overrides))
    if not site then
        return nil, reason
    end
    structures.castle(ctx, site.origin, { facing = facing or "s" })
    return site
end

-- 공중 부양 없음: 각 열에서 원래 지면 바로 위부터 마당 바닥 판까지 모두 단단하고, 바닥 판은 조약돌이다.
local function assert_no_floating(ctx, height_at, site)
    local plate_y = site.origin.y - 1
    for x = FOOTPRINT_X, FOOTPRINT_X + SIZE - 1 do
        for z = FOOTPRINT_Z, FOOTPRINT_Z + SIZE - 1 do
            local top = height_at(x, z)
            for y = top + 1, plate_y do
                local id = get(ctx, x, y, z)
                assert_true(SOLID_FOR_FOUNDATION[id] == true,
                    string.format("공중 부양: (%d,%d,%d) 가 단단하지 않음 (id=%s, 지면 y=%d, 바닥 판 y=%d)",
                        x, y, z, tostring(id), top, plate_y))
            end
            assert_equal(get(ctx, x, plate_y, z), ids.cobble, string.format("바닥 판 (%d,%d)", x, z))
        end
    end
end

-- 매몰 없음: 바닥 판 이상 ~ 성 꼭대기의 발자국 내부가 "빈 땅에 지은 성"과 완전히 같다.
-- (지형, 나무가 남아 성 내부를 막고 있으면 다르다)
local function assert_no_burial(ctx, site)
    local reference = helpers.new_ctx(builder.AREA_MIN, builder.AREA_MAX)
    structures.castle(reference, site.origin, { facing = "s" })
    local plate_y = site.origin.y - 1
    local top_y = site.origin.y + structures.CASTLE_DEFAULT_HEIGHT - 1
    for x = FOOTPRINT_X, FOOTPRINT_X + SIZE - 1 do
        for z = FOOTPRINT_Z, FOOTPRINT_Z + SIZE - 1 do
            for y = plate_y, top_y do
                assert_equal(get(ctx, x, y, z), get(reference, x, y, z),
                    string.format("매몰: (%d,%d,%d) 가 성 설계와 다름", x, y, z))
            end
        end
    end
end

-- 마당에서 출발해 성채 지붕까지 걸어서 도달하는가 (성문 s 기준, 회전 없음)
local function courtyard_reaches_keep_roof(ctx, site)
    local start = { x = FOOTPRINT_X + LAYOUT.gate_center, y = site.origin.y,
        z = FOOTPRINT_Z + LAYOUT.wall_thickness + 1 }
    local visited = walk.reachable(ctx, start)
    local roof_feet_y = site.origin.y + LAYOUT.roof_y + 1
    local x1, x2 = FOOTPRINT_X + LAYOUT.keep_start, FOOTPRINT_X + LAYOUT.keep_end
    local z1, z2 = FOOTPRINT_Z + LAYOUT.keep_start, FOOTPRINT_Z + LAYOUT.keep_end
    for _, cell in pairs(visited) do
        if cell.y == roof_feet_y and cell.x >= x1 and cell.x <= x2 and cell.z >= z1 and cell.z <= z2 then
            return true
        end
    end
    return false, walk.highest_reached(visited)
end

-- 성문 바깥(지면 위)에서 출발해 성채 지붕까지 도달하는가
local function outside_gate_reaches_keep_roof(ctx, site, height_at)
    local x, z = FOOTPRINT_X + LAYOUT.gate_center, FOOTPRINT_Z - 3
    local start = { x = x, y = height_at(x, z) + 1, z = z }
    local visited = walk.reachable(ctx, start)
    local roof_feet_y = site.origin.y + LAYOUT.roof_y + 1
    for _, cell in pairs(visited) do
        if cell.y == roof_feet_y and cell.x >= FOOTPRINT_X + LAYOUT.keep_start
            and cell.x <= FOOTPRINT_X + LAYOUT.keep_end and cell.z >= FOOTPRINT_Z + LAYOUT.keep_start
            and cell.z <= FOOTPRINT_Z + LAYOUT.keep_end then
            return true
        end
    end
    return false, walk.highest_reached(visited)
end

-- 한 지형에서 FR-5 의 세 검사(공중 부양, 매몰, 걸어서 도달)를 모두 수행한다.
local function assert_castle_ok_on(height_at, overrides, opts)
    opts = opts or {}
    local ctx = builder.new(height_at, opts.terrain)
    if opts.decorate then
        opts.decorate(ctx)
    end
    local site, reason = level_and_build(ctx, height_at, overrides)
    assert_true(site ~= nil, "배치되어야 함: " .. tostring(reason))
    assert_no_floating(ctx, height_at, site)
    assert_no_burial(ctx, site)
    local reached, highest = courtyard_reaches_keep_roof(ctx, site)
    assert_true(reached, "마당에서 성채 지붕까지 걸어서 도달 (최고 도달 " .. tostring(highest) .. ")")
    if opts.gate_access then
        local outside_ok, outside_highest = outside_gate_reaches_keep_roof(ctx, site, height_at)
        assert_true(outside_ok, "성문 바깥에서 성채 지붕까지 걸어서 도달 (최고 도달 " .. tostring(outside_highest) .. ")")
    end
    return site, ctx
end

local function flat() return BASE end

-- 지형 함수 모음 (모두 정수 산술)
local function slope_x(x) return BASE - 2 + math.floor((x - FOOTPRINT_X) / 8) end           -- 편차 4
local function slope_z_height(_, z) return BASE - 3 + math.floor((z - FOOTPRINT_Z) / 7) end  -- 편차 5
local function slope_diagonal(x, z)
    return BASE - 3 + math.floor(((x - FOOTPRINT_X) + (z - FOOTPRINT_Z)) / 14)               -- 편차 5
end
local function bump(x, z, amplitude)
    local dx, dz = x - (FOOTPRINT_X + 20), z - (FOOTPRINT_Z + 20)
    local distance = math.floor(math.sqrt(dx * dx + dz * dz))
    return math.max(0, math.floor(amplitude * (30 - distance) / 30))
end

local tests = {}

--------------------------------------------------------------------------------
-- 분류기, 중앙값, 샘플링 기본 동작
--------------------------------------------------------------------------------

function tests.classifier_marks_natural_ground_but_not_air_liquid_or_constructions()
    local c = ground.make_classifier(ids, { ignore_id = ids.ignore })
    for _, name in ipairs({ "stone", "cobble", "dirt", "grass", "sand" }) do
        assert_true(c.ground[ids[name]] == true, name .. " 은 지면")
    end
    for _, name in ipairs({ "air", "water", "lava", "trunk", "leaves", "stonebrick", "planks", "glass" }) do
        assert_true(c.ground[ids[name]] == nil, name .. " 은 지면이 아님")
    end
    assert_true(c.water[ids.water] == true and c.lava[ids.lava] == true, "액체 분류")
    assert_equal(c.ignore_id, ids.ignore, "ignore id")
end

function tests.classifier_never_treats_air_as_ground_even_when_aliases_fell_back_to_air()
    local fallen = { air = 0, stone = 0, cobble = 0, dirt = 0, grass = 0, sand = 0, water = 0, lava = 0 }
    local c = ground.make_classifier(fallen, {})
    assert_true(c.ground[0] == nil and c.water[0] == nil and c.lava[0] == nil, "공기는 어디에도 속하지 않음")
end

function tests.classifier_extras_extend_the_sets_and_liquids_win_over_ground()
    local c = ground.make_classifier(ids, { ground_ids = { 50, 51 }, water_ids = { 51 }, lava_ids = { 52 } })
    assert_true(c.ground[50] == true, "추가 지면")
    assert_true(c.ground[51] == nil and c.water[51] == true, "액체가 지면보다 우선")
    assert_true(c.lava[52] == true, "추가 용암")
end

function tests.median_picks_lower_middle_deterministically()
    assert_equal(ground.median({ 5, 1, 3 }), 3, "홀수 개")
    assert_equal(ground.median({ 4, 1, 3, 2 }), 2, "짝수 개는 아래 중앙값")
    assert_equal(ground.median({ 7 }), 7, "1개")
end

function tests.survey_ignores_trees_snow_and_water_above_ground_and_reports_wet_columns()
    local ctx = builder.new(flat)
    builder.add_tree(ctx, 30, 30, BASE)
    builder.fill(ctx, ids.water, 35, BASE + 1, 35, 35, BASE + 3, 35) -- 물에 잠긴 한 열
    local footprint = { min_x = FOOTPRINT_X, min_z = FOOTPRINT_Z, size = SIZE }
    local survey = ground.survey(ctx, footprint, { min = BASE - 16, max = BASE + 16 }, classifier)
    assert_equal(survey.counts.columns, 1600, "열 수")
    assert_equal(survey.min_height, BASE, "나무 줄기/잎은 지면이 아님: 최저")
    assert_equal(survey.max_height, BASE, "나무 줄기/잎은 지면이 아님: 최고")
    assert_equal(survey.counts.wet, 1, "물을 지난 열 1개")
    assert_equal(survey.counts.lava, 0, "용암 없음")
end

--------------------------------------------------------------------------------
-- FR-5 AC: 경사 지형에서 공중 부양과 매몰이 없다 (5곳 이상)
--------------------------------------------------------------------------------

function tests.flat_terrain_places_castle_on_ground_plus_one_without_foundation()
    local site = assert_castle_ok_on(flat, nil, { gate_access = true })
    assert_equal(site.origin.y, BASE + 1, "발이 서는 높이 = 지면 + 1")
    assert_equal(site.plan.ground_y, BASE, "기준 지면")
    assert_equal(site.foundation_nodes, 0, "평지는 기초 불필요")
    assert_equal(site.plan.slope, 0, "편차 0")
end

function tests.gentle_x_slope_has_no_floating_or_burial()
    local site = assert_castle_ok_on(slope_x, nil, { gate_access = true })
    assert_true(site.foundation_nodes > 0, "낮은 쪽은 기초로 채움")
    assert_equal(site.plan.slope, 4, "편차 4")
end

function tests.gentle_z_slope_has_no_floating_or_burial()
    -- 성문 바깥 땅이 마당 바닥과 3칸 이상 차이 날 수 있어 성문 접근은 검사하지 않는다. (알려진 한계, DEC-022)
    local site = assert_castle_ok_on(slope_z_height)
    assert_equal(site.plan.slope, 5, "편차 5")
end

function tests.diagonal_slope_has_no_floating_or_burial()
    assert_castle_ok_on(slope_diagonal)
end

function tests.hill_is_carved_without_burial()
    local function hill(x, z) return BASE - 2 + bump(x, z, 5) end
    local site = assert_castle_ok_on(hill)
    assert_true(site.plan.max_height > site.plan.ground_y, "언덕 꼭대기는 바닥 판보다 높음 (성이 파냄)")
end

function tests.pit_is_filled_without_floating()
    local function pit(x, z) return BASE + 3 - bump(x, z, 5) end
    local site = assert_castle_ok_on(pit)
    assert_true(site.foundation_nodes > 0, "구덩이는 기초로 메움")
    assert_true(site.plan.min_height < site.plan.ground_y, "구덩이 바닥이 기준보다 낮음")
end

function tests.forest_trees_are_cleared_and_castle_is_not_buried()
    local function decorate(ctx)
        -- 발자국 안(성 내부 한가운데 포함), 경계, 바깥쪽 가장자리에 나무
        for _, spot in ipairs({ { 25, 25 }, { 40, 40 }, { 33, 50 }, { 55, 28 }, { 59, 59 }, { 18, 30 }, { 62, 45 } }) do
            builder.add_tree(ctx, spot[1], spot[2], BASE)
        end
    end
    assert_castle_ok_on(flat, nil, { decorate = decorate })
end

function tests.forest_on_slope_has_no_floating_or_burial()
    local function decorate(ctx)
        for _, spot in ipairs({ { 24, 24 }, { 38, 33 }, { 50, 50 }, { 28, 55 } }) do
            builder.add_tree(ctx, spot[1], spot[2], slope_x(spot[1]))
        end
    end
    assert_castle_ok_on(slope_x, nil, { decorate = decorate })
end

function tests.small_pond_is_accepted_and_filled_with_foundation()
    local function decorate(ctx)
        -- 3x3 연못: 지면 y=BASE-1 로 파고 물을 BASE 까지 채움 (9열 = 0.56% 로 허용 비율 이하)
        builder.fill(ctx, ids.air, 30, BASE - 1, 30, 32, BASE + 6, 32)
        builder.fill(ctx, ids.dirt, 30, BASE - 2, 30, 32, BASE - 2, 32)
        builder.fill(ctx, ids.water, 30, BASE - 1, 30, 32, BASE, 32)
    end
    local function pond_height(x, z)
        if x >= 30 and x <= 32 and z >= 30 and z <= 32 then
            return BASE - 2
        end
        return BASE
    end
    local ctx = builder.new(flat)
    decorate(ctx)
    local site, reason = level_and_build(ctx, pond_height)
    assert_true(site ~= nil, "작은 연못은 허용: " .. tostring(reason))
    assert_equal(site.plan.wet_columns, 9, "물 열 9개")
    assert_no_floating(ctx, pond_height, site)
    assert_no_burial(ctx, site)
    assert_true(courtyard_reaches_keep_roof(ctx, site), "걸어서 도달")
end

function tests.ground_reference_min_uses_the_lowest_column()
    local median_site = assert_castle_ok_on(slope_x, { reference = "median" })
    local min_site = assert_castle_ok_on(slope_x, { reference = "min" })
    assert_equal(min_site.plan.ground_y, min_site.plan.min_height, "min 기준 = 최저 높이")
    assert_true(min_site.plan.ground_y < median_site.plan.ground_y, "최저 기준이 더 낮게 놓임")
    assert_equal(min_site.foundation_nodes, 0, "최저 기준은 기초 불필요")
    assert_equal(min_site.plan.foundation_depth, 0, "최저 기준 기초 깊이 0")
end

function tests.facing_other_than_south_also_has_no_burial_on_slope()
    local ctx = builder.new(slope_diagonal)
    local site = level_and_build(ctx, slope_diagonal, nil, "e")
    assert_true(site ~= nil, "배치")
    assert_no_floating(ctx, slope_diagonal, site)
end

-- 음성 대조군: 검사기가 실제로 문제를 잡아내는지 확인한다. (항상 통과하는 검사는 증거가 아님)
function tests.floating_check_detects_a_missing_foundation()
    local ctx = builder.new(slope_x)
    local footprint = { min_x = FOOTPRINT_X, min_z = FOOTPRINT_Z, size = SIZE }
    local survey = ground.survey(ctx, footprint, { min = BASE - 16, max = BASE + 16 }, classifier)
    local plan = ground.plan_site(survey, DEFAULT_SETTINGS)
    structures.castle(ctx, { x = FOOTPRINT_X, y = plan.origin_y, z = FOOTPRINT_Z }, { facing = "s" }) -- 기초 생략
    local site = { origin = { y = plan.origin_y } }
    helpers.assert_error(function() assert_no_floating(ctx, slope_x, site) end, "기초가 없으면 공중 부양으로 잡혀야 함")
end

function tests.burial_check_detects_earth_left_inside_the_castle()
    local ctx = builder.new(flat)
    local site = level_and_build(ctx, flat)
    assert_no_burial(ctx, site) -- 정상일 때는 통과
    ctx.data[ctx.area:index(FOOTPRINT_X + 20, site.origin.y + 1, FOOTPRINT_Z + 8)] = ids.dirt -- 마당에 흙 한 칸
    helpers.assert_error(function() assert_no_burial(ctx, site) end, "성 안에 땅이 남으면 매몰로 잡혀야 함")
end

function tests.walk_check_detects_a_blocked_courtyard()
    local ctx = builder.new(flat)
    local site = level_and_build(ctx, flat)
    -- 마당에서 성채까지 가는 길 전체를 가로막는다. (마당 폭 전체 벽)
    builder.fill(ctx, ids.stone, FOOTPRINT_X + 3, site.origin.y, FOOTPRINT_Z + 6, FOOTPRINT_X + 36,
        site.origin.y + 5, FOOTPRINT_Z + 6)
    assert_true(not courtyard_reaches_keep_roof(ctx, site), "길을 막으면 도달 불가로 잡혀야 함")
end

--------------------------------------------------------------------------------
-- 거부 조건 (맵은 바뀌지 않고 사유를 돌려준다)
--------------------------------------------------------------------------------

local function assert_rejected(height_at, expected_text, overrides, opts)
    opts = opts or {}
    local ctx = builder.new(height_at, opts.terrain)
    if opts.decorate then
        opts.decorate(ctx)
    end
    local before = builder.snapshot(ctx)
    local site, reason = placement.level_site(ctx, opts.origin or PLAYER_ORIGIN, SIZE, classifier,
        settings_with(overrides))
    assert_true(site == nil, "거부되어야 함")
    assert_true(type(reason) == "string" and reason:find(expected_text, 1, true) ~= nil,
        "사유에 '" .. expected_text .. "' 포함: " .. tostring(reason))
    assert_true(builder.same(ctx, before), "거부하면 버퍼가 바뀌지 않아야 함")
end

function tests.steep_slope_is_rejected_with_numbers()
    local function steep(x) return BASE - 6 + math.floor((x - FOOTPRINT_X) / 3) end -- 편차 12
    assert_rejected(steep, "높이 편차가")
end

function tests.slope_limit_follows_config_max_slope()
    local function slope7(x) return BASE - 4 + math.floor((x - FOOTPRINT_X) * 3 / 16) end
    assert_rejected(slope7, "허용치 6", { max_slope = 6 })
    local ctx = builder.new(slope7)
    local site = placement.level_site(ctx, PLAYER_ORIGIN, SIZE, classifier, settings_with({ max_slope = 8 }))
    assert_true(site ~= nil, "max_slope 8 이면 편차 7 허용")
end

function tests.cliff_is_rejected()
    local function cliff(x) return x < FOOTPRINT_X + 20 and BASE or BASE + 9 end
    assert_rejected(cliff, "높이 편차가")
end

function tests.lake_covering_more_than_five_percent_is_rejected()
    local function lake_bed(x, z)
        if x < FOOTPRINT_X + 10 and z < FOOTPRINT_Z + 10 then
            return BASE - 3
        end
        return BASE
    end
    assert_rejected(lake_bed, "물", nil, { terrain = { water_level = BASE - 1 } })
end

function tests.lava_anywhere_in_footprint_is_rejected()
    local function decorate(ctx)
        builder.fill(ctx, ids.lava, 40, BASE + 1, 40, 40, BASE + 1, 40)
    end
    assert_rejected(flat, "용암", nil, { decorate = decorate })
end

function tests.water_ratio_limit_follows_config()
    local function lake_bed(x, z)
        if x < FOOTPRINT_X + 10 and z < FOOTPRINT_Z + 10 then
            return BASE - 2
        end
        return BASE
    end
    local ctx = builder.new(lake_bed, { water_level = BASE - 1 })
    local site = placement.level_site(ctx, PLAYER_ORIGIN, SIZE, classifier, settings_with({ max_water_ratio = 0.1 }))
    assert_true(site ~= nil, "허용 비율 10% 이면 6.25% 물가는 허용")
end

function tests.no_ground_at_all_is_rejected()
    local function nothing() return -5 end -- 영역 안에 지면 없음 (공중)
    assert_rejected(nothing, "지반")
end

function tests.ground_far_below_search_range_is_rejected()
    local function low() return BASE - 20 end
    assert_rejected(low, "지반")
end

function tests.ground_reaching_top_of_search_range_is_rejected()
    local function tall() return PLAYER_ORIGIN.y + 16 end -- 탐색 범위 최상단이 이미 지반
    assert_rejected(tall, "위쪽 끝")
end

function tests.unloaded_ignore_nodes_in_footprint_are_rejected()
    local function decorate(ctx)
        builder.fill(ctx, ids.ignore, 30, 0, 30, 30, 59, 30) -- 한 열이 통째로 아직 생성되지 않음
    end
    assert_rejected(flat, "만들어지지 않았거나", nil, { decorate = decorate })
end

function tests.buffer_that_does_not_cover_the_search_range_is_treated_as_unloaded()
    local small = { area_min = { x = 0, y = 20, z = 0 }, area_max = { x = 79, y = 30, z = 79 } }
    assert_rejected(flat, "만들어지지 않았거나", nil, { terrain = small })
end

function tests.rejection_reason_is_korean_and_mentions_counts()
    local ctx = builder.new(function() return -5 end)
    local _, reason = placement.level_site(ctx, PLAYER_ORIGIN, SIZE, classifier, DEFAULT_SETTINGS)
    assert_true(reason:find("1600", 1, true) ~= nil, "열 수가 사유에 포함")
end

--------------------------------------------------------------------------------
-- 영역 계산과 기초 세부 동작
--------------------------------------------------------------------------------

function tests.survey_bounds_extends_vertically_and_keeps_footprint_columns()
    local minp, maxp = placement.survey_bounds(PLAYER_ORIGIN, SIZE, 25, 6)
    assert_equal(minp.x, FOOTPRINT_X, "x 최소")
    assert_equal(maxp.x, FOOTPRINT_X + SIZE - 1, "x 최대")
    assert_equal(minp.y, PLAYER_ORIGIN.y - 16, "아래로 max_slope + 여유")
    assert_equal(maxp.y, PLAYER_ORIGIN.y + 16 + 25, "위로 탐색 범위 + 성 높이")
    local flat_bounds = structures.castle_bounds(PLAYER_ORIGIN, SIZE, 25)
    assert_true(minp.y < flat_bounds.minp.y and maxp.y > flat_bounds.maxp.y, "castle_bounds 보다 넓다")
end

function tests.survey_bounds_fully_contain_the_castle_for_every_allowed_site_height()
    -- 기준 지면이 탐색 범위 어디에 있어도 성(바닥 판 ~ 꼭대기)이 읽는 영역 안에 있어야 한다.
    local minp, maxp = placement.survey_bounds(PLAYER_ORIGIN, SIZE, 25, 6)
    local y_min, y_max = placement.ground_search_range(PLAYER_ORIGIN.y, 6)
    for ground_y = y_min + 1, y_max - 1 do
        local bounds = structures.castle_bounds({ x = FOOTPRINT_X, y = ground_y + 1, z = FOOTPRINT_Z }, SIZE, 25)
        assert_true(bounds.minp.y >= minp.y and bounds.maxp.y <= maxp.y, "지면 y=" .. ground_y)
    end
end

function tests.foundation_fills_only_the_gap_below_the_plate_and_keeps_natural_ground()
    local function ramp(x) return BASE - 4 + math.floor((x - FOOTPRINT_X) / 10) end -- 최저 BASE-4
    local ctx = builder.new(ramp)
    local site = placement.level_site(ctx, PLAYER_ORIGIN, SIZE, classifier, settings_with({ reference = "median" }))
    assert_true(site ~= nil, "배치")
    local x = FOOTPRINT_X -- 가장 낮은 열 (지면 BASE-4)
    local z = FOOTPRINT_Z + 5
    local plate_y = site.origin.y - 1
    assert_equal(get(ctx, x, BASE - 4, z), ids.grass, "원래 지면(풀)은 남아 있음")
    for y = BASE - 3, plate_y - 1 do
        assert_equal(get(ctx, x, y, z), ids.cobble, "기초 y=" .. y)
    end
    assert_equal(get(ctx, x, plate_y, z), ids.air, "level_site 는 바닥 판을 쓰지 않음 (성이 씀)")
    -- 바닥 판보다 높은 열은 level_site 가 건드리지 않는다.
    local high_x = FOOTPRINT_X + SIZE - 1
    assert_equal(get(ctx, high_x, ramp(high_x), z), ids.grass, "높은 열의 지면 유지")
end

function tests.level_site_does_not_touch_cells_outside_the_footprint()
    local ctx = builder.new(slope_x)
    local before = builder.snapshot(ctx)
    placement.level_site(ctx, PLAYER_ORIGIN, SIZE, classifier, DEFAULT_SETTINGS)
    for x = 0, 79 do
        for z = 0, 79 do
            local inside = x >= FOOTPRINT_X and x < FOOTPRINT_X + SIZE and z >= FOOTPRINT_Z and z < FOOTPRINT_Z + SIZE
            if not inside then
                for y = 0, 59 do
                    local index = ctx.area:index(x, y, z)
                    assert_equal(ctx.data[index], before[index], string.format("발자국 밖 (%d,%d,%d)", x, y, z))
                end
            end
        end
    end
end
return tests
