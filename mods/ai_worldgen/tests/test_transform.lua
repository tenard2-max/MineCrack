-- tests/test_transform.lua
-- transform.lua (블루프린트 회전용 좌표/param2 변환) 검증.

local helpers = require("helpers")
local transform = require("transform")

local assert_equal = helpers.assert_equal
local assert_true = helpers.assert_true

local tests = {}

function tests.normalize_facing_accepts_letters_words_and_korean()
    assert_equal(transform.normalize_facing("N"), "n", "대문자")
    assert_equal(transform.normalize_facing("  east "), "e", "공백과 전체 이름")
    assert_equal(transform.normalize_facing("남"), "s", "한글")
    assert_equal(transform.normalize_facing("west"), "w", "west")
    assert_equal(transform.normalize_facing("x"), nil, "알 수 없는 값")
    assert_equal(transform.normalize_facing(nil), nil, "nil")
    assert_equal(transform.normalize_facing(5), nil, "숫자")
end

function tests.facing_turns_follow_clockwise_order()
    assert_equal(transform.facing_to_turns("s"), 0, "남=0")
    assert_equal(transform.facing_to_turns("w"), 1, "서=1")
    assert_equal(transform.facing_to_turns("n"), 2, "북=2")
    assert_equal(transform.facing_to_turns("e"), 3, "동=3")
    assert_equal(transform.facing_to_turns("q"), nil, "잘못된 방향")
end

function tests.rotate_dir_turns_south_clockwise_to_west()
    -- 표준 방향(남, -z)을 시계 방향으로 한 번 돌리면 서(-x)가 되어야 한다.
    local west_dx, west_dz = transform.rotate_dir(0, -1, 1)
    assert_equal(west_dx, -1, "남->서 dx")
    assert_equal(west_dz, 0, "남->서 dz")
    local north_dx, north_dz = transform.rotate_dir(0, -1, 2)
    assert_equal(north_dx, 0, "남->북 dx")
    assert_equal(north_dz, 1, "남->북 dz")
    local east_dx, east_dz = transform.rotate_dir(0, -1, 3)
    assert_equal(east_dx, 1, "남->동 dx")
    assert_equal(east_dz, 0, "남->동 dz")
    local back_dx, back_dz = transform.rotate_dir(0, -1, 4)
    assert_equal(back_dx, 0, "네 번 돌리면 원래 방향 dx")
    assert_equal(back_dz, -1, "네 번 돌리면 원래 방향 dz")
end

function tests.facing_dir_roundtrip_matches_turns()
    -- 표준 방향(남)의 방향 벡터를 turns 만큼 돌린 결과가 해당 방향 문자의 벡터와 같아야 한다.
    for facing, turns in pairs(transform.FACING_TURNS) do
        local dx, dz = transform.facing_to_dir("s")
        local rdx, rdz = transform.rotate_dir(dx, dz, turns)
        local expected_dx, expected_dz = transform.facing_to_dir(facing)
        assert_equal(rdx, expected_dx, "방향 " .. facing .. " dx")
        assert_equal(rdz, expected_dz, "방향 " .. facing .. " dz")
    end
end

function tests.rotate_cell_is_a_bijection_on_the_footprint()
    local size = 6
    for turns = 0, 3 do
        local seen = {}
        for lx = 0, size - 1 do
            for lz = 0, size - 1 do
                local rx, rz = transform.rotate_cell(lx, lz, size, turns)
                assert_true(rx >= 0 and rx < size and rz >= 0 and rz < size, "발자국 안에 머무름")
                local key = rx * 100 + rz
                assert_true(not seen[key], "서로 다른 칸이 같은 칸으로 가면 안 됨")
                seen[key] = true
            end
        end
    end
end

function tests.rotate_cell_four_turns_is_identity_and_moves_gate_side()
    local size = 40
    local rx, rz = transform.rotate_cell(7, 13, size, 4)
    assert_equal(rx, 7, "4번 회전 x")
    assert_equal(rz, 13, "4번 회전 z")
    -- 표준 방향의 앞쪽 변(lz=0)은 서쪽 회전(turns=1)에서 x=0 쪽 변이 된다.
    rx = transform.rotate_cell(10, 0, size, 1)
    assert_equal(rx, 0, "남쪽 변 -> 서쪽 변(x=0)")
    -- 북쪽(turns=2)은 z 가 가장 큰 변
    local _, north_z = transform.rotate_cell(10, 0, size, 2)
    assert_equal(north_z, size - 1, "남쪽 변 -> 북쪽 변(z=size-1)")
    -- 동쪽(turns=3)은 x 가 가장 큰 변
    local east_x = transform.rotate_cell(10, 0, size, 3)
    assert_equal(east_x, size - 1, "남쪽 변 -> 동쪽 변(x=size-1)")
end

function tests.rotate_cell_matches_rotate_dir_for_offsets()
    -- 칸 (lx, lz) 에서 방향 d 만큼 떨어진 칸은, 회전 후에도 "회전한 방향" 만큼 떨어져 있어야 한다.
    local size = 40
    for turns = 0, 3 do
        local ax, az = transform.rotate_cell(10, 10, size, turns)
        local bx, bz = transform.rotate_cell(13, 10, size, turns) -- +x 로 3칸
        local ddx, ddz = transform.rotate_dir(1, 0, turns)
        assert_equal(bx - ax, ddx * 3, "회전한 방향으로 3칸 (x), turns=" .. turns)
        assert_equal(bz - az, ddz * 3, "회전한 방향으로 3칸 (z), turns=" .. turns)
    end
end

function tests.facedir_rotation_matches_direction_rotation()
    -- facedir(방향->값)과 회전(값->값)이 서로 일치해야 한다: 어떤 방향이든 값을 돌린 결과 = 방향을 돌린 결과의 값
    local directions = { { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }
    for _, direction in ipairs(directions) do
        for turns = 0, 3 do
            local rotated_value = transform.rotate_facedir(transform.dir_to_facedir(direction[1], direction[2]), turns)
            local rdx, rdz = transform.rotate_dir(direction[1], direction[2], turns)
            assert_equal(rotated_value, transform.dir_to_facedir(rdx, rdz), "facedir 회전 일치")
        end
    end
end

function tests.wallmounted_rotation_matches_direction_rotation()
    local directions = { { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }
    for _, direction in ipairs(directions) do
        for turns = 0, 3 do
            local value = transform.dir_to_wallmounted(direction[1], direction[2])
            local rotated_value = transform.rotate_wallmounted(value, turns)
            local rdx, rdz = transform.rotate_dir(direction[1], direction[2], turns)
            assert_equal(rotated_value, transform.dir_to_wallmounted(rdx, rdz), "wallmounted 회전 일치")
        end
    end
    assert_equal(transform.rotate_wallmounted(0, 1), 0, "천장(0)은 회전해도 그대로")
    assert_equal(transform.rotate_wallmounted(1, 3), 1, "바닥(1)은 회전해도 그대로")
end

function tests.param2_conventions_match_luanti_definitions()
    -- core.dir_to_facedir: +z=0, +x=1, -z=2, -x=3
    assert_equal(transform.dir_to_facedir(0, 1), 0, "+z")
    assert_equal(transform.dir_to_facedir(1, 0), 1, "+x")
    assert_equal(transform.dir_to_facedir(0, -1), 2, "-z")
    assert_equal(transform.dir_to_facedir(-1, 0), 3, "-x")
    -- core.dir_to_wallmounted: +x=2, -x=3, +z=4, -z=5
    assert_equal(transform.dir_to_wallmounted(1, 0), 2, "+x")
    assert_equal(transform.dir_to_wallmounted(-1, 0), 3, "-x")
    assert_equal(transform.dir_to_wallmounted(0, 1), 4, "+z")
    assert_equal(transform.dir_to_wallmounted(0, -1), 5, "-z")
end

function tests.rotate_facedir_rejects_non_horizontal_values()
    helpers.assert_error(function() transform.rotate_facedir(7, 1) end, "수평이 아닌 facedir 는 거부")
end

function tests.rotate_angle_turns_clockwise()
    local rotated = transform.rotate_angle(0, 1)
    assert_true(math.abs(rotated + math.pi / 2) < 1e-12, "+x 방향을 시계 방향으로 돌리면 -z 방향(-pi/2)")
    assert_true(math.abs(transform.rotate_angle(1.0, 4) - 1.0) < 1e-12, "4번 돌리면 원래 각도")
end

return tests
