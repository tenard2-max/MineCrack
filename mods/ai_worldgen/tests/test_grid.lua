-- tests/test_grid.lua
-- 결정적 배치 격자(grid.lua, FR-6) 검증: 재현성, 구역 안 배치 규칙, 밀도, 청크 범위와 겹치는 성 찾기.
-- 난수는 tests/helpers.lua 의 결정적 대체 PRNG 를 주입한다. (엔진의 PcgRandom 은 서버 통합 테스트에서 확인)

local helpers = require("helpers")
local grid = require("grid")

local assert_equal = helpers.assert_equal
local assert_true = helpers.assert_true

local function params_with(overrides)
    local params = {
        world_seed = 20260101,
        region_size = 256,
        castle_size = 40,
        density = 0.05,
        rng_factory = helpers.rng_factory,
    }
    for key, value in pairs(overrides or {}) do
        params[key] = value
    end
    return params
end

local function same_plan(a, b)
    return a.has_castle == b.has_castle and a.x == b.x and a.z == b.z and a.facing == b.facing
        and a.size == b.size and a.region_x == b.region_x and a.region_z == b.region_z
end

local tests = {}

function tests.region_of_uses_floor_division_for_negative_coordinates()
    assert_equal(grid.region_of(0, 256), 0, "0")
    assert_equal(grid.region_of(255, 256), 0, "255")
    assert_equal(grid.region_of(256, 256), 1, "256")
    assert_equal(grid.region_of(-1, 256), -1, "-1")
    assert_equal(grid.region_of(-256, 256), -1, "-256")
    assert_equal(grid.region_of(-257, 256), -2, "-257")
end

function tests.region_seed_is_stable_nonnegative_and_differs_between_regions()
    local seen = {}
    for region_x = -6, 6 do
        for region_z = -6, 6 do
            local seed = grid.region_seed(20260101, region_x, region_z)
            assert_true(seed >= 0 and seed < 2147483647, "범위")
            assert_equal(seed, grid.region_seed(20260101, region_x, region_z), "같은 입력 같은 시드")
            assert_true(not seen[seed], string.format("구역 (%d,%d) 시드 충돌", region_x, region_z))
            seen[seed] = true
        end
    end
    assert_true(grid.region_seed(1, 3, 4) ~= grid.region_seed(2, 3, 4), "월드 시드가 다르면 다른 시드")
end

function tests.region_seed_accepts_huge_world_seeds_without_error()
    local seed = grid.region_seed(9007199254740991, -5, 7) -- 2^53 - 1
    assert_true(seed >= 0 and seed < 2147483647, "범위")
end

function tests.plan_is_identical_no_matter_how_often_or_in_what_order_it_is_computed()
    local params = params_with({ density = 0.5 })
    local first = {}
    for region_x = -3, 3 do
        for region_z = -3, 3 do
            first[region_x .. "," .. region_z] = grid.plan_region(params, region_x, region_z)
        end
    end
    -- 역순으로, 다른 구역을 사이사이 계산하면서 다시 구한다.
    for region_x = 3, -3, -1 do
        for region_z = 3, -3, -1 do
            grid.plan_region(params, region_z, region_x)
            assert_true(same_plan(first[region_x .. "," .. region_z], grid.plan_region(params, region_x, region_z)),
                string.format("구역 (%d,%d) 결과가 달라짐", region_x, region_z))
        end
    end
end

function tests.footprint_always_stays_inside_its_region_with_margin()
    local params = params_with({ density = 1 })
    for _, spec in ipairs({ { 256, 40 }, { 64, 32 }, { 96, 40 }, { 80, 56 } }) do
        local region_size, castle_size = spec[1], spec[2]
        params.region_size, params.castle_size = region_size, castle_size
        for region_x = -8, 8 do
            for region_z = -8, 8 do
                local plan = grid.plan_region(params, region_x, region_z)
                assert_true(plan.has_castle, "밀도 1 이면 항상 성")
                local region_min, region_max = grid.region_bounds(region_x, region_z, region_size)
                assert_true(plan.x >= region_min.x + grid.REGION_MARGIN, "서쪽 여유")
                assert_true(plan.z >= region_min.z + grid.REGION_MARGIN, "남쪽 여유")
                assert_true(plan.x + castle_size - 1 <= region_max.x - grid.REGION_MARGIN, "동쪽 여유")
                assert_true(plan.z + castle_size - 1 <= region_max.z - grid.REGION_MARGIN, "북쪽 여유")
            end
        end
    end
end

function tests.density_zero_and_one_are_exact_and_default_is_about_five_percent()
    local zero = params_with({ density = 0 })
    local one = params_with({ density = 1 })
    local default = params_with({})
    local total, with_default = 0, 0
    for region_x = -25, 24 do
        for region_z = -25, 24 do
            total = total + 1
            assert_true(not grid.plan_region(zero, region_x, region_z).has_castle, "밀도 0")
            assert_true(grid.plan_region(one, region_x, region_z).has_castle, "밀도 1")
            if grid.plan_region(default, region_x, region_z).has_castle then
                with_default = with_default + 1
            end
        end
    end
    local ratio = with_default / total
    assert_true(ratio > 0.03 and ratio < 0.07,
        string.format("기본 밀도 5%% 근처여야 함 (실제 %.2f%%, %d/%d)", ratio * 100, with_default, total))
end

function tests.changing_density_keeps_positions_and_facings_and_only_adds_castles()
    local sparse, dense = params_with({ density = 0.05 }), params_with({ density = 0.5 })
    for region_x = -10, 10 do
        for region_z = -10, 10 do
            local a = grid.plan_region(sparse, region_x, region_z)
            local b = grid.plan_region(dense, region_x, region_z)
            assert_true(a.x == b.x and a.z == b.z and a.facing == b.facing, "밀도가 달라도 위치/방향 동일")
            assert_true(not a.has_castle or b.has_castle, "밀도를 올리면 기존 성은 유지")
        end
    end
end

function tests.all_four_facings_and_varied_positions_occur()
    local params = params_with({ density = 1 })
    local facings, xs = {}, {}
    for region_x = -10, 10 do
        for region_z = -10, 10 do
            local plan = grid.plan_region(params, region_x, region_z)
            facings[plan.facing] = true
            xs[plan.x - region_x * 256] = true
        end
    end
    for _, facing in ipairs({ "n", "e", "s", "w" }) do
        assert_true(facings[facing], "방향 " .. facing .. " 이 나와야 함")
    end
    local distinct = 0
    for _ in pairs(xs) do
        distinct = distinct + 1
    end
    assert_true(distinct > 100, "위치가 다양해야 함 (서로 다른 x 오프셋 " .. distinct .. "개)")
end

function tests.different_world_seed_or_offset_gives_a_different_layout()
    local a, b = params_with({ world_seed = 1 }), params_with({ world_seed = 2 })
    local different = 0
    for region_x = 0, 9 do
        for region_z = 0, 9 do
            local plan_a, plan_b = grid.plan_region(a, region_x, region_z), grid.plan_region(b, region_x, region_z)
            if plan_a.x ~= plan_b.x or plan_a.z ~= plan_b.z or plan_a.facing ~= plan_b.facing then
                different = different + 1
            end
        end
    end
    assert_true(different > 80, "시드가 다르면 대부분 다른 배치 (" .. different .. "/100)")
end

function tests.rng_is_drawn_exactly_four_times_in_fixed_order_regardless_of_density_or_room()
    for _, overrides in ipairs({ { density = 0 }, { density = 1 }, { region_size = 64, castle_size = 60 } }) do
        local calls = {}
        local params = params_with(overrides)
        params.rng_factory = function(seed)
            local inner = helpers.rng_factory(seed)
            return {
                next = function(_, lower, upper)
                    calls[#calls + 1] = { lower, upper }
                    return inner:next(lower, upper)
                end,
            }
        end
        grid.plan_region(params, 2, -3)
        assert_equal(#calls, 4, "난수 호출 횟수")
        assert_equal(calls[1][1] .. "," .. calls[1][2], "0,9999", "1번째: 성 여부")
        assert_equal(calls[4][1] .. "," .. calls[4][2], "1,4", "4번째: 방향")
    end
end

function tests.region_too_small_for_the_castle_makes_no_castle_and_explains_why()
    local params = params_with({ region_size = 64, castle_size = 60, density = 1 })
    local plan = grid.plan_region(params, 0, 0)
    assert_true(not plan.has_castle, "성 없음")
    assert_true(plan.reason ~= nil and plan.reason:find("작아", 1, true) ~= nil, "사유 안내")
    local list = grid.castles_overlapping({ x = -100, z = -100 }, { x = 200, z = 200 }, params)
    assert_equal(#list, 0, "청크 질의도 비어 있음")
    assert_equal(grid.min_region_size(60), 76, "필요한 최소 구역 크기")
end

function tests.region_with_zero_slack_places_the_castle_at_the_margin()
    local params = params_with({ region_size = 72, castle_size = 40, density = 1 }) -- 72 - 40 - 16 = 16 여유
    local tight = params_with({ region_size = 56, castle_size = 40, density = 1 })    -- 56 - 40 - 16 = 0 여유
    for region_x = -2, 2 do
        local plan = grid.plan_region(tight, region_x, 0)
        assert_equal(plan.x, region_x * 56 + grid.REGION_MARGIN, "여유 0: 마진 위치에 고정")
        assert_equal(plan.z, grid.REGION_MARGIN, "여유 0: z")
    end
    assert_true(grid.plan_region(params, 0, 0).x <= grid.REGION_MARGIN + 16, "여유 16: 범위 안")
end

-- 청크 범위와 겹치는 성 목록은 이웃 구역까지 전부 훑은 결과(전수 조사)와 같아야 한다. (빠지는 성이 없음)
function tests.castles_overlapping_matches_exhaustive_search_for_chunk_aligned_ranges()
    local params = params_with({ density = 0.4, region_size = 128, castle_size = 40 })
    local checked_with_castles = 0
    for chunk_x = -4, 4 do
        for chunk_z = -4, 4 do
            -- Luanti 의 맵 청크: 80 노드, 경계가 -32 + 80k
            local minp = { x = -32 + 80 * chunk_x, y = -32, z = -32 + 80 * chunk_z }
            local maxp = { x = minp.x + 79, y = minp.y + 79, z = minp.z + 79 }
            local found = grid.castles_overlapping(minp, maxp, params)

            local expected = {}
            for region_z = -8, 8 do
                for region_x = -8, 8 do
                    local plan = grid.plan_region(params, region_x, region_z)
                    if plan.has_castle and grid.footprint_overlaps(plan, minp, maxp) then
                        expected[#expected + 1] = plan
                    end
                end
            end
            assert_equal(#found, #expected, string.format("청크 (%d,%d) 겹치는 성 개수", chunk_x, chunk_z))
            for i = 1, #found do
                assert_true(same_plan(found[i], expected[i]), "같은 성, 같은 순서")
            end
            if #found > 0 then
                checked_with_castles = checked_with_castles + 1
            end
        end
    end
    assert_true(checked_with_castles > 10, "성이 걸친 청크가 충분히 검사됨 (" .. checked_with_castles .. ")")
end

function tests.castle_straddling_a_chunk_boundary_is_reported_by_both_chunks_identically()
    local params = params_with({ density = 1, region_size = 128, castle_size = 40 })
    local straddling = 0
    for region_x = -3, 3 do
        local plan = grid.plan_region(params, region_x, 0)
        local boundary = -32 + 80 * math.ceil((plan.x + 32) / 80) -- 성 왼쪽 가장자리 다음 청크 경계
        if boundary > plan.x and boundary <= plan.x + plan.size - 1 then
            straddling = straddling + 1
            local left_min, left_max = { x = boundary - 80, z = plan.z }, { x = boundary - 1, z = plan.z + 5 }
            local right_min, right_max = { x = boundary, z = plan.z }, { x = boundary + 79, z = plan.z + 5 }
            local left_plan, right_plan
            for _, found in ipairs(grid.castles_overlapping(left_min, left_max, params)) do
                if found.region_x == region_x then left_plan = found end
            end
            for _, found in ipairs(grid.castles_overlapping(right_min, right_max, params)) do
                if found.region_x == region_x then right_plan = found end
            end
            assert_true(left_plan ~= nil and right_plan ~= nil, "양쪽 청크가 모두 같은 성을 앎")
            assert_true(same_plan(left_plan, right_plan), "양쪽 청크의 계획이 동일")
        end
    end
    assert_true(straddling >= 1, "경계에 걸친 성이 최소 1개 검사됨")
end

return tests
