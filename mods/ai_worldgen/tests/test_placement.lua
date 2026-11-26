-- tests/test_placement.lua
-- placement.lua (플레이어 전방 배치 계산) 검증.

local helpers = require("helpers")
local placement = require("placement")

local assert_equal = helpers.assert_equal

local tests = {}

function tests.cardinal_from_yaw_covers_four_directions()
    -- yaw 0 = +z(북), pi/2 = -x(서), pi = -z(남), 3pi/2 = +x(동)
    local facing = placement.cardinal_from_yaw(0)
    assert_equal(facing, "n", "yaw 0 은 북")
    assert_equal(placement.cardinal_from_yaw(math.pi / 2), "w", "yaw pi/2 는 서")
    assert_equal(placement.cardinal_from_yaw(math.pi), "s", "yaw pi 는 남")
    assert_equal(placement.cardinal_from_yaw(3 * math.pi / 2), "e", "yaw 3pi/2 는 동")
end

function tests.cardinal_from_yaw_returns_matching_direction_vector()
    local _, dx, dz = placement.cardinal_from_yaw(math.pi / 2)
    assert_equal(dx, -1, "서쪽 dx")
    assert_equal(dz, 0, "서쪽 dz")
end

function tests.cardinal_from_yaw_snaps_diagonals_to_a_single_axis()
    local _, dx, dz = placement.cardinal_from_yaw(math.pi / 4 + 0.01) -- 북서 쪽, 서 쪽이 더 가까움
    assert_equal(dx, -1, "대각선은 한 축으로 정리")
    assert_equal(dz, 0, "다른 축은 0")
end

function tests.footprint_ahead_north_puts_near_edge_20_ahead()
    local origin = placement.footprint_ahead({ x = 5, y = 70, z = 5 }, 0, 1, 40, 20)
    assert_equal(origin.z, 25, "가까운 변이 z=25 (플레이어 5 + 20)")
    assert_equal(origin.x, 5 - 20, "좌우 중심")
    assert_equal(origin.y, 70, "발 높이 유지")
end

function tests.footprint_ahead_south_extends_toward_negative_z()
    local origin = placement.footprint_ahead({ x = 0, y = 10, z = 0 }, 0, -1, 40, 20)
    -- 전방 -z: 가까운 변 z=-20, 먼 변 z=-59 -> 최소 모서리 z=-59
    assert_equal(origin.z, -59, "최소 모서리 z")
    assert_equal(origin.x, -20, "좌우 중심")
end

function tests.footprint_ahead_east_and_west()
    local east = placement.footprint_ahead({ x = 0, y = 0, z = 0 }, 1, 0, 40, 20)
    assert_equal(east.x, 20, "동쪽: 가까운 변이 x=20")
    assert_equal(east.z, -20, "좌우 중심")
    local west = placement.footprint_ahead({ x = 0, y = 0, z = 0 }, -1, 0, 40, 20)
    assert_equal(west.x, -59, "서쪽: 최소 모서리 x=-59")
end

function tests.footprint_never_contains_the_player()
    -- 4방향 모두, 플레이어 위치는 발자국 바깥(가까운 변보다 앞쪽 20칸 전)에 있어야 한다.
    local directions = { { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } }
    for _, direction in ipairs(directions) do
        local origin = placement.footprint_ahead({ x = 100, y = 0, z = -50 }, direction[1], direction[2], 40, 20)
        local inside = origin.x <= 100 and 100 <= origin.x + 39 and origin.z <= -50 and -50 <= origin.z + 39
        assert_equal(inside, false, "플레이어가 성 안에 있으면 안 됨")
    end
end

function tests.gate_faces_the_player_by_default()
    assert_equal(placement.gate_facing_toward_player("n"), "s", "북쪽을 보면 성문은 남쪽(플레이어 쪽)")
    assert_equal(placement.gate_facing_toward_player("s"), "n", "남쪽을 보면 성문은 북쪽")
    assert_equal(placement.gate_facing_toward_player("e"), "w", "동쪽을 보면 성문은 서쪽")
    assert_equal(placement.gate_facing_toward_player("w"), "e", "서쪽을 보면 성문은 동쪽")
end

return tests
