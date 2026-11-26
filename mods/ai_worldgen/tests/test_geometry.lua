-- tests/test_geometry.lua
-- geometry.lua 단위 테스트 (FR-3 AC: 3x3x3 같은 작은 입력으로 검증).

local helpers = require("helpers")
local geometry = require("geometry")

local ids = helpers.ids
local get = helpers.get
local assert_equal = helpers.assert_equal
local assert_true = helpers.assert_true

local tests = {}

function tests.fill_box_fills_exact_volume()
    local ctx = helpers.new_ctx()
    local written = geometry.fill_box(ctx, { x = 1, y = 1, z = 1 }, { x = 3, y = 3, z = 3 }, ids.stone)
    assert_equal(written, 27, "3x3x3 = 27")
    assert_equal(helpers.count_non_air(ctx), 27, "버퍼에 정확히 27개")
    assert_equal(get(ctx, 1, 1, 1), ids.stone, "최소 모서리")
    assert_equal(get(ctx, 3, 3, 3), ids.stone, "최대 모서리")
    assert_equal(get(ctx, 4, 3, 3), ids.air, "바깥은 비어 있어야 함")
end

function tests.fill_box_accepts_reversed_corners()
    local ctx = helpers.new_ctx()
    geometry.fill_box(ctx, { x = 3, y = 3, z = 3 }, { x = 1, y = 1, z = 1 }, ids.stone)
    assert_equal(helpers.count_non_air(ctx), 27, "p1/p2 순서가 뒤집혀도 동일")
end

function tests.fill_box_clips_to_area()
    local ctx = helpers.new_ctx({ x = 0, y = 0, z = 0 }, { x = 4, y = 4, z = 4 })
    local written = geometry.fill_box(ctx, { x = -5, y = -5, z = -5 }, { x = 100, y = 100, z = 100 }, ids.stone)
    assert_equal(written, 125, "영역 전체(5^3)만 기록")
    assert_equal(helpers.count_non_air(ctx), 125, "영역 밖 쓰기 없음")
end

function tests.fill_box_fully_outside_writes_nothing()
    local ctx = helpers.new_ctx()
    local written = geometry.fill_box(ctx, { x = 50, y = 50, z = 50 }, { x = 60, y = 60, z = 60 }, ids.stone)
    assert_equal(written, 0, "영역 밖은 0")
end

function tests.fill_box_writes_param2_and_resets_stale_value()
    local ctx = helpers.new_ctx()
    geometry.fill_box(ctx, { x = 1, y = 1, z = 1 }, { x = 1, y = 1, z = 1 }, ids.stone, 7)
    assert_equal(ctx.param2[ctx.area:index(1, 1, 1)], 7, "param2 기록")
    geometry.fill_box(ctx, { x = 1, y = 1, z = 1 }, { x = 1, y = 1, z = 1 }, ids.stone)
    assert_equal(ctx.param2[ctx.area:index(1, 1, 1)], 0, "param2 생략 시 0으로 덮어씀")
end

function tests.fill_box_rounds_fractional_coordinates()
    local ctx = helpers.new_ctx()
    geometry.fill_box(ctx, { x = 1.4, y = 1.6, z = 0.6 }, { x = 1.4, y = 1.6, z = 0.6 }, ids.stone)
    assert_equal(get(ctx, 1, 2, 1), ids.stone, "반올림된 좌표에 기록")
    assert_equal(helpers.count_non_air(ctx), 1, "1개만")
end

function tests.fill_hollow_box_3x3x3_has_single_air_core()
    local ctx = helpers.new_ctx()
    geometry.fill_hollow_box(ctx, { x = 1, y = 1, z = 1 }, { x = 3, y = 3, z = 3 }, ids.wall)
    assert_equal(helpers.count_non_air(ctx), 26, "27 - 중심 1")
    assert_equal(get(ctx, 2, 2, 2), ids.air, "중심은 공기")
end

function tests.fill_hollow_box_uses_floor_and_ceiling_ids()
    local ctx = helpers.new_ctx()
    geometry.fill_hollow_box(ctx, { x = 0, y = 0, z = 0 }, { x = 4, y = 4, z = 4 }, ids.wall, ids.floor, ids.roof)
    assert_equal(get(ctx, 2, 0, 2), ids.floor, "바닥")
    assert_equal(get(ctx, 2, 4, 2), ids.roof, "천장")
    assert_equal(get(ctx, 0, 2, 2), ids.wall, "옆벽")
    assert_equal(get(ctx, 2, 2, 2), ids.air, "내부")
end

function tests.fill_hollow_box_open_top_when_ceiling_is_air()
    local ctx = helpers.new_ctx()
    geometry.fill_hollow_box(ctx, { x = 0, y = 0, z = 0 }, { x = 4, y = 4, z = 4 }, ids.wall, ids.floor, ids.air)
    assert_equal(get(ctx, 2, 4, 2), ids.air, "천장이 공기면 뚜껑 없음")
end

function tests.fill_hollow_box_thin_box_is_solid()
    local ctx = helpers.new_ctx()
    geometry.fill_hollow_box(ctx, { x = 0, y = 0, z = 0 }, { x = 1, y = 5, z = 5 }, ids.wall)
    assert_equal(helpers.count_non_air(ctx), 2 * 6 * 6, "내부가 없으면 전부 벽")
end

function tests.carve_box_clears_nodes()
    local ctx = helpers.new_ctx()
    geometry.fill_box(ctx, { x = 0, y = 0, z = 0 }, { x = 5, y = 5, z = 5 }, ids.stone)
    local carved = geometry.carve_box(ctx, { x = 1, y = 1, z = 1 }, { x = 2, y = 2, z = 2 })
    assert_equal(carved, 8, "2x2x2")
    assert_equal(helpers.count_non_air(ctx), 216 - 8, "비운 만큼 감소")
end

function tests.carve_box_requires_air_id()
    local ctx = helpers.new_ctx()
    ctx.ids = {}
    helpers.assert_error(function()
        geometry.carve_box(ctx, { x = 0, y = 0, z = 0 }, { x = 1, y = 1, z = 1 })
    end, "air id 없으면 에러")
end

function tests.in_area_checks_bounds()
    local ctx = helpers.new_ctx({ x = 0, y = 0, z = 0 }, { x = 3, y = 3, z = 3 })
    assert_true(geometry.in_area(ctx, { x = 0, y = 0, z = 0 }), "최소 모서리 포함")
    assert_true(geometry.in_area(ctx, { x = 3, y = 3, z = 3 }), "최대 모서리 포함")
    assert_true(not geometry.in_area(ctx, { x = 4, y = 0, z = 0 }), "x 초과")
    assert_true(not geometry.in_area(ctx, { x = 0, y = -1, z = 0 }), "y 미만")
end

function tests.battlements_alternate_and_keep_corners()
    local ctx = helpers.new_ctx()
    -- 7x7 테두리, 높이 y=5, step=1 : 블록/틈 번갈아
    geometry.battlements(ctx, { x = 0, y = 5, z = 0 }, { x = 6, y = 5, z = 6 }, ids.stone, 1)
    assert_equal(get(ctx, 0, 5, 0), ids.stone, "모서리(0,0)")
    assert_equal(get(ctx, 6, 5, 0), ids.stone, "모서리(6,0)")
    assert_equal(get(ctx, 0, 5, 6), ids.stone, "모서리(0,6)")
    assert_equal(get(ctx, 6, 5, 6), ids.stone, "모서리(6,6)")
    assert_equal(get(ctx, 1, 5, 0), ids.air, "틈")
    assert_equal(get(ctx, 2, 5, 0), ids.stone, "블록")
    assert_equal(get(ctx, 3, 5, 3), ids.air, "중앙(내부)은 비어 있음")
end

function tests.battlements_step_two_makes_pairs()
    local ctx = helpers.new_ctx()
    geometry.battlements(ctx, { x = 0, y = 5, z = 0 }, { x = 10, y = 5, z = 10 }, ids.stone, 2)
    assert_equal(get(ctx, 0, 5, 0), ids.stone, "x=0 블록")
    assert_equal(get(ctx, 1, 5, 0), ids.stone, "x=1 블록")
    assert_equal(get(ctx, 2, 5, 0), ids.air, "x=2 틈")
    assert_equal(get(ctx, 3, 5, 0), ids.air, "x=3 틈")
    assert_equal(get(ctx, 4, 5, 0), ids.stone, "x=4 블록")
end

function tests.battlements_pattern_is_symmetric_so_rotation_keeps_the_look()
    -- 각 변이 양 끝에서 대칭이어야 90도 돌려도 모양이 같다 (x 변과 z 변 모두)
    for _, size in ipairs({ 7, 10, 11, 40 }) do
        local ctx = helpers.new_ctx({ x = 0, y = 0, z = 0 }, { x = 45, y = 5, z = 45 })
        geometry.battlements(ctx, { x = 0, y = 2, z = 0 }, { x = size - 1, y = 2, z = size - 1 }, ids.stone, 1)
        for i = 0, size - 1 do
            assert_equal(get(ctx, i, 2, 0), get(ctx, size - 1 - i, 2, 0), "남쪽 변 좌우 대칭 크기 " .. size)
            assert_equal(get(ctx, 0, 2, i), get(ctx, 0, 2, size - 1 - i), "서쪽 변 대칭 크기 " .. size)
            assert_equal(get(ctx, i, 2, 0), get(ctx, 0, 2, i), "변끼리 같은 패턴 크기 " .. size)
            assert_equal(get(ctx, i, 2, 0), get(ctx, i, 2, size - 1), "마주보는 변도 같은 패턴 크기 " .. size)
        end
    end
end

function tests.cylinder_battlements_makes_checkerboard_on_the_ring_only()
    local ctx = helpers.new_ctx({ x = -8, y = 0, z = -8 }, { x = 8, y = 10, z = 8 })
    local written = geometry.cylinder_battlements(ctx, { x = 0, y = 0, z = 0 }, 4, 5, ids.stone)
    assert_true(written > 4, "여러 개의 톱니")
    assert_equal(get(ctx, 4, 5, 0), ids.stone, "(4,0) 짝수 합: 블록")
    assert_equal(get(ctx, 3, 5, 0), ids.air, "(3,0) 안쪽 칸은 비어 있음")
    assert_equal(get(ctx, 4, 5, 1), ids.air, "(4,1) 홀수 합: 틈")
    assert_equal(get(ctx, 0, 5, 0), ids.air, "중심은 비어 있음")
    assert_equal(get(ctx, 4, 4, 0), ids.air, "다른 높이에는 쓰지 않음")
    -- 90도 회전해도 같은 모양: (dx, dz) -> (dz, -dx)
    for dx = -4, 4 do
        for dz = -4, 4 do
            assert_equal(get(ctx, dx, 5, dz), get(ctx, dz, 5, -dx), "회전 대칭")
        end
    end
end

-- 나선 계단: 오를 수 있는지(인접, 1칸 상승, 겹침 없음, 머리 위 공간)를 검증한다.
function tests.spiral_stair_is_climbable()
    for radius = 1, 6 do
        local ctx = helpers.new_ctx({ x = -10, y = 0, z = -10 }, { x = 10, y = 40, z = 10 })
        local written, steps = geometry.spiral_stair(ctx, { x = 0, y = 0, z = 0 }, radius, 1, 30, ids.step, ids.pillar)
        assert_equal(#steps, 30, "계단 수 (반지름 " .. radius .. ")")
        assert_equal(written, 30 + 30, "계단 30 + 기둥 30")
        for i = 2, #steps do
            local previous, current = steps[i - 1], steps[i]
            assert_equal(current.y - previous.y, 1, "한 칸씩 상승")
            local dx = math.abs(current.x - previous.x)
            local dz = math.abs(current.z - previous.z)
            assert_true(dx <= 1 and dz <= 1, "인접해야 함 (반지름 " .. radius .. ", 단계 " .. i .. ")")
            assert_true(dx + dz > 0, "같은 칸에 겹치면 안 됨")
        end
        -- 머리 위 2칸은 비어 있어야 한다 (다른 단계의 계단이 침범하지 않음)
        for i = 1, #steps do
            local step = steps[i]
            assert_equal(get(ctx, step.x, step.y + 1, step.z), ids.air, "머리 위 1칸")
            assert_equal(get(ctx, step.x, step.y + 2, step.z), ids.air, "머리 위 2칸")
        end
    end
end

function tests.spiral_stair_clockwise_differs_from_counterclockwise()
    local ctx_a = helpers.new_ctx({ x = -10, y = 0, z = -10 }, { x = 10, y = 20, z = 10 })
    local ctx_b = helpers.new_ctx({ x = -10, y = 0, z = -10 }, { x = 10, y = 20, z = 10 })
    local _, steps_a = geometry.spiral_stair(ctx_a, { x = 0, y = 0, z = 0 }, 4, 1, 6, ids.step, nil)
    local _, steps_b = geometry.spiral_stair(
        ctx_b, { x = 0, y = 0, z = 0 }, 4, 1, 6, ids.step, nil, { clockwise = true })
    assert_true(steps_a[3].z ~= steps_b[3].z, "회전 방향이 반대")
end

function tests.arch_opening_has_rounded_top()
    local ctx = helpers.new_ctx()
    geometry.fill_box(ctx, { x = 0, y = 0, z = 0 }, { x = 8, y = 8, z = 1 }, ids.stone)
    -- 폭 5, 높이 6 개구부를 벽(z 0~1)에 뚫는다.
    geometry.arch(ctx, { x = 2, y = 0, z = 0 }, { x = 6, y = 5, z = 1 }, "x", ids.air)
    assert_equal(get(ctx, 4, 0, 0), ids.air, "바닥 중앙 개구")
    assert_equal(get(ctx, 2, 0, 1), ids.air, "아래쪽 가장자리 개구 (깊이 전체)")
    assert_equal(get(ctx, 4, 5, 0), ids.air, "맨 윗줄 중앙 개구")
    assert_equal(get(ctx, 2, 5, 0), ids.stone, "맨 윗줄 가장자리는 벽 (둥근 모서리)")
    assert_equal(get(ctx, 1, 0, 0), ids.stone, "개구부 밖은 벽 유지")
end

function tests.arch_supports_z_axis()
    local ctx = helpers.new_ctx()
    geometry.fill_box(ctx, { x = 0, y = 0, z = 0 }, { x = 1, y = 8, z = 8 }, ids.stone)
    geometry.arch(ctx, { x = 0, y = 0, z = 2 }, { x = 1, y = 5, z = 6 }, "z", ids.air)
    assert_equal(get(ctx, 0, 0, 4), ids.air, "z 축 폭 방향 개구")
    assert_equal(get(ctx, 1, 0, 2), ids.air, "깊이(x) 전체 개구")
end

function tests.arch_rejects_invalid_axis()
    local ctx = helpers.new_ctx()
    helpers.assert_error(function()
        geometry.arch(ctx, { x = 0, y = 0, z = 0 }, { x = 3, y = 3, z = 3 }, "y", ids.air)
    end, "잘못된 axis")
end

function tests.cylinder_tower_is_hollow_with_floor_and_roof()
    local ctx = helpers.new_ctx({ x = -8, y = 0, z = -8 }, { x = 8, y = 20, z = 8 })
    geometry.cylinder_tower(ctx, { x = 0, y = 0, z = 0 }, 4, 1, 10, ids.wall,
        { floor_id = ids.floor, roof_id = ids.roof })
    assert_equal(get(ctx, 4, 5, 0), ids.wall, "벽 (반지름 지점)")
    assert_equal(get(ctx, 0, 5, 0), ids.air, "내부 중앙은 비어 있음")
    assert_equal(get(ctx, 0, 1, 0), ids.floor, "바닥")
    assert_equal(get(ctx, 0, 10, 0), ids.roof, "지붕")
    assert_equal(get(ctx, 5, 5, 0), ids.air, "원통 밖은 비어 있음")
    assert_equal(get(ctx, 4, 4, 4), ids.air, "사각 모서리는 원 밖")
end

function tests.cylinder_tower_wall_is_closed_ring()
    -- 각 높이에서 벽 링을 4방향으로 따라가도 틈이 없어야 한다: 반지름 3 원 위의 8방향 점 검사
    local ctx = helpers.new_ctx({ x = -8, y = 0, z = -8 }, { x = 8, y = 10, z = 8 })
    geometry.cylinder_tower(ctx, { x = 0, y = 0, z = 0 }, 3, 1, 3, ids.wall)
    local directions = { { 3, 0 }, { -3, 0 }, { 0, 3 }, { 0, -3 }, { 2, 2 }, { -2, 2 }, { 2, -2 }, { -2, -2 } }
    for _, direction in ipairs(directions) do
        assert_equal(get(ctx, direction[1], 2, direction[2]), ids.wall,
            "벽 링 (" .. direction[1] .. "," .. direction[2] .. ")")
    end
end

function tests.cylinder_tower_radius_one_is_solid()
    local ctx = helpers.new_ctx()
    local written = geometry.cylinder_tower(ctx, { x = 5, y = 0, z = 5 }, 1, 1, 2, ids.wall)
    assert_equal(written, 3 * 3 * 2, "반지름 1 은 3x3 속이 참")
end

function tests.pyramid_roof_shrinks_each_layer()
    local ctx = helpers.new_ctx()
    local written, top_y = geometry.pyramid_roof(ctx, { x = 0, y = 2, z = 0 }, { x = 4, y = 2, z = 4 }, ids.roof)
    assert_equal(written, 25 + 9 + 1, "5x5 + 3x3 + 1x1")
    assert_equal(top_y, 4, "꼭대기 y")
    assert_equal(get(ctx, 2, 4, 2), ids.roof, "꼭대기 1칸")
    assert_equal(get(ctx, 0, 3, 0), ids.air, "두 번째 층은 안쪽으로 들어감")
end

function tests.pyramid_roof_handles_rectangle()
    local ctx = helpers.new_ctx()
    local written, top_y = geometry.pyramid_roof(ctx, { x = 0, y = 0, z = 0 }, { x = 5, y = 0, z = 2 }, ids.roof)
    assert_equal(written, 6 * 3 + 4 * 1, "6x3 + 4x1")
    assert_equal(top_y, 1, "꼭대기 y")
end

function tests.fill_sphere_has_expected_shape()
    local ctx = helpers.new_ctx({ x = -6, y = -6, z = -6 }, { x = 6, y = 6, z = 6 })
    geometry.fill_sphere(ctx, { x = 0, y = 0, z = 0 }, 3, ids.stone)
    assert_equal(get(ctx, 3, 0, 0), ids.stone, "축 방향 끝")
    assert_equal(get(ctx, 0, -3, 0), ids.stone, "축 방향 끝")
    assert_equal(get(ctx, 3, 3, 3), ids.air, "모서리는 구 밖")
    assert_equal(get(ctx, 4, 0, 0), ids.air, "반지름 밖")
    -- 대칭성
    assert_equal(get(ctx, 2, 1, 1), get(ctx, -2, -1, -1), "점대칭")
end

function tests.fill_sphere_clips_to_area()
    local ctx = helpers.new_ctx({ x = 0, y = 0, z = 0 }, { x = 3, y = 3, z = 3 })
    geometry.fill_sphere(ctx, { x = 0, y = 0, z = 0 }, 10, ids.stone)
    assert_equal(helpers.count_non_air(ctx), 64, "영역 전체가 구 안에 들어감")
end

return tests
