-- ai_worldgen_selftest (개발 전용)
-- 플레이어 없이 서버만 띄운 상태에서 ai_worldgen 의 채팅 명령어 경로를 끝까지 실행해 보고,
-- 결과를 로그의 "[SELFTEST]" 줄로 남긴 뒤 서버를 종료한다.
-- 실행: tools/run_selftest.ps1

local TESTER_NAME = "selftest"
-- 가짜 플레이어 위치. 지면 보정 시나리오가 set_player_position 으로 옮긴다.
local player_position = { x = 0, y = 100, z = 0 }
-- 지형 생성 범위: 기존 성곽/기하 테스트(x -40..128) + 지면 보정 시나리오(x 130..470, z 0..230, y 최대 150)
local EMERGE_MIN = { x = -64, y = 70, z = -64 }
local EMERGE_MAX = { x = 480, y = 150, z = 240 }
-- 기존 테스트용 평지 판(지면 y=99). 지면 보정이 켜져 있으면 성은 자연 지형이 아니라 이 평지에 지어진다.
local FLAT_BASE_MIN = { x = -64, z = -64 }
local FLAT_BASE_MAX = { x = 100, z = 80 }
local FAILSAFE_SECONDS = 300

local terrain_scenarios = dofile(core.get_modpath(core.get_current_modname()) .. "/terrain_scenarios.lua")

-- ai_worldgen.castle_ground_adjust = false 로 서버를 띄우면 M3 평지 모드(발 높이를 바닥으로 가정)를 검증한다.
local ground_adjust_enabled = core.settings:get_bool("ai_worldgen.castle_ground_adjust", true)

-- 가짜 플레이어가 바라보는 방향(yaw). 0 이면 +z(북)를 본다.
local player_yaw = 0

-- 성곽 기대값: 플레이어 (0,100,0), yaw 0 이므로 발자국은 x -20..19, z 20..59, 바닥 y=100 (M3 평지 가정)
local CASTLE_ORIGIN = { x = -20, y = 100, z = 20 }
local CASTLE_SIZE = 40
local CASTLE_TIME_LIMIT_MS = 1000
local GATE_OPEN_CELLS = 15  -- 폭 5 x 벽 두께 3

local pass_count, fail_count = 0, 0

local function report(condition, label)
    if condition then
        pass_count = pass_count + 1
        core.log("action", "[SELFTEST] PASS " .. label)
    else
        fail_count = fail_count + 1
        core.log("error", "[SELFTEST] FAIL " .. label)
    end
end

local function finish()
    core.log("action", string.format("[SELFTEST] DONE pass=%d fail=%d", pass_count, fail_count))
    core.request_shutdown("selftest finished", false, 0)
end

-- 채팅 명령어를 플레이어 없이 직접 호출한다. (권한 검사는 건너뛰지만 명령어 내부 경로는 동일)
local function run_command(command_name, param)
    local definition = core.registered_chatcommands[command_name]
    if not definition then
        return false, "명령어 미등록: " .. command_name
    end
    return definition.func(TESTER_NAME, param)
end

-- 기존 성이 남아 있으면 지면 보정이 성 위에 짓기를 거부하므로(의도된 동작), 성을 새로 짓기 전에 평지로 되돌린다.
local function reset_flat_ground()
    terrain_scenarios.build_flat_base(FLAT_BASE_MIN, FLAT_BASE_MAX)
end

local function set_player_position(x, y, z)
    player_position.x, player_position.y, player_position.z = x, y, z
end

-- 가짜 플레이어: 명령어가 core.get_player_by_name 으로 위치를 읽는다.
local function install_fake_player()
    local original = core.get_player_by_name
    core.get_player_by_name = function(name)
        if name == TESTER_NAME then
            return {
                get_pos = function() return player_position end,
                get_look_horizontal = function() return player_yaw end,
            }
        end
        return original(name)
    end
end

local function node_name_at(x, y, z)
    return core.get_node({ x = x, y = y, z = z }).name
end

-- 성곽 발자국의 한 변(성문이 생기는 벽 두께 3칸 띠)에서 바닥 높이의 공기 칸 수를 센다.
local GATE_STRIPS = {
    s = { x1 = 9, x2 = 30, z1 = 0, z2 = 2 },
    n = { x1 = 9, x2 = 30, z1 = 37, z2 = 39 },
    w = { x1 = 0, x2 = 2, z1 = 9, z2 = 30 },
    e = { x1 = 37, x2 = 39, z1 = 9, z2 = 30 },
}

local function count_air_in_strip(strip)
    local count = 0
    for x = strip.x1, strip.x2 do
        for z = strip.z1, strip.z2 do
            if node_name_at(CASTLE_ORIGIN.x + x, CASTLE_ORIGIN.y, CASTLE_ORIGIN.z + z) == "air" then
                count = count + 1
            end
        end
    end
    return count
end

local function check_gate_only_on(facing, label)
    for side, strip in pairs(GATE_STRIPS) do
        local expected = (side == facing) and GATE_OPEN_CELLS or 0
        report(count_air_in_strip(strip) == expected,
            string.format("%s: %s쪽 벽 통로 칸 수 = %d", label, side, expected))
    end
end

-- 성곽 발자국 전체를 훑어 특정 노드의 위치/param2 목록을 모은다.
local function collect_nodes(node_name, y_min, y_max)
    local found = {}
    for x = CASTLE_ORIGIN.x, CASTLE_ORIGIN.x + CASTLE_SIZE - 1 do
        for z = CASTLE_ORIGIN.z, CASTLE_ORIGIN.z + CASTLE_SIZE - 1 do
            for y = y_min, y_max do
                local pos = { x = x, y = y, z = z }
                local node = core.get_node(pos)
                if node.name == node_name then
                    found[#found + 1] = { pos = pos, param2 = node.param2 }
                end
            end
        end
    end
    return found
end

local function is_solid_wall(pos)
    local name = node_name_at(pos.x, pos.y, pos.z)
    return name ~= "air" and name ~= "ignore" and name:find("torch", 1, true) == nil
end

-- 횃불: 모든 wallmounted 횃불이 엔진 규칙(wallmounted_to_dir)이 가리키는 쪽의 벽에 붙어 있어야 한다.
local function check_torches_attach_to_walls(label)
    local torches = collect_nodes("mcl_torches:torch_wall", CASTLE_ORIGIN.y, CASTLE_ORIGIN.y + 24)
    report(#torches >= 20, string.format("%s: 벽 횃불 %d개 (20개 이상)", label, #torches))
    local detached = 0
    for _, torch in ipairs(torches) do
        local direction = core.wallmounted_to_dir(torch.param2)
        local wall_pos = vector.add(torch.pos, direction)
        if not is_solid_wall(wall_pos) then
            detached = detached + 1
            core.log("error", string.format("[SELFTEST] 벽에서 떨어진 횃불 (%d,%d,%d) param2=%d",
                torch.pos.x, torch.pos.y, torch.pos.z, torch.param2))
        end
    end
    report(detached == 0, string.format("%s: 모든 횃불이 벽에 붙어 있음 (떨어진 횃불 %d개)", label, detached))
end

-- 입구 계단: 노드가 성채 중심 쪽으로 올라가야 하고, 문은 아래/위 2칸이 있어야 한다.
local function check_entrance(label)
    local center_x = CASTLE_ORIGIN.x + (CASTLE_SIZE - 1) / 2
    local center_z = CASTLE_ORIGIN.z + (CASTLE_SIZE - 1) / 2
    local stairs = collect_nodes("mcl_stairs:stair_stonebrick", CASTLE_ORIGIN.y, CASTLE_ORIGIN.y)
    report(#stairs == 3, string.format("%s: 입구 계단 노드 3개 (실제 %d)", label, #stairs))
    for _, stair in ipairs(stairs) do
        local direction = core.facedir_to_dir(stair.param2 % 4)
        local to_x, to_z = center_x - stair.pos.x, center_z - stair.pos.z
        local toward_center
        if math.abs(to_x) > math.abs(to_z) then
            toward_center = { x = to_x > 0 and 1 or -1, z = 0 }
        else
            toward_center = { x = 0, z = to_z > 0 and 1 or -1 }
        end
        report(direction.x == toward_center.x and direction.z == toward_center.z,
            string.format("%s: 계단 (%d,%d) 이 성채 쪽으로 오름", label, stair.pos.x, stair.pos.z))
    end
    local doors_bottom = collect_nodes("mcl_doors:wooden_door_b_1", CASTLE_ORIGIN.y, CASTLE_ORIGIN.y + 5)
    local doors_top = collect_nodes("mcl_doors:wooden_door_t_1", CASTLE_ORIGIN.y, CASTLE_ORIGIN.y + 5)
    report(#doors_bottom == 1 and #doors_top == 1, label .. ": 문 아래/위 노드 각 1개")
    if #doors_bottom == 1 and #doors_top == 1 then
        report(doors_top[1].pos.y == doors_bottom[1].pos.y + 1 and doors_top[1].pos.x == doors_bottom[1].pos.x
            and doors_top[1].pos.z == doors_bottom[1].pos.z, label .. ": 문 위 노드가 아래 노드 바로 위")
    end
end

local function check_paramtype2_definitions()
    local torch_def = core.registered_nodes["mcl_torches:torch_wall"]
    report(torch_def ~= nil and torch_def.paramtype2 == "wallmounted", "벽 횃불 paramtype2 = wallmounted")
    local stair_def = core.registered_nodes["mcl_stairs:stair_stonebrick"]
    report(stair_def ~= nil and (stair_def.paramtype2 == "4dir" or stair_def.paramtype2 == "facedir"),
        "계단 paramtype2 = 4dir/facedir")
    local door_def = core.registered_nodes["mcl_doors:wooden_door_b_1"]
    report(door_def ~= nil and (door_def.paramtype2 == "4dir" or door_def.paramtype2 == "facedir"),
        "문 paramtype2 = 4dir/facedir")
end

-- /spawn_castle 네 방향 + 기본 + 잘못된 인자 + /undo_last 복구
local function run_castle_tests()
    check_paramtype2_definitions()

    -- 사용법/오류 처리
    local ok, message = run_command("spawn_castle", "up")
    report(ok == false and tostring(message):find("사용법", 1, true) ~= nil, "spawn_castle 잘못된 인자는 사용법 안내")
    ok = run_command("spawn_castle", "n e")
    report(ok == false, "spawn_castle 인자 2개는 거부")

    -- /undo_last 복구: 성 짓기 전 표본을 저장해 두고, 성 -> undo 후 비교
    local probes = {
        { 0, 100, 40 }, { 0, 105, 40 }, { 0, 115, 40 }, { -20, 100, 20 }, { 19, 124, 59 },
        { 0, 100, 31 }, { 0, 101, 31 }, { -15, 108, 25 }, { 10, 100, 55 }, { 0, 99, 21 },
    }
    local function sample()
        local names = {}
        for i, p in ipairs(probes) do
            names[i] = node_name_at(p[1], p[2], p[3])
        end
        return names
    end
    local before = sample()

    local started = core.get_us_time()
    ok, message = run_command("spawn_castle", "s")
    local elapsed_ms = (core.get_us_time() - started) / 1000
    report(ok == true, "spawn_castle s 성공")
    core.log("action", "[SELFTEST] spawn_castle s 출력: " .. tostring(message))
    report(elapsed_ms < CASTLE_TIME_LIMIT_MS, string.format("spawn_castle 1초 이내 (%.0f ms)", elapsed_ms))
    local after = sample()
    local changed = 0
    for i = 1, #probes do
        if after[i] ~= before[i] then
            changed = changed + 1
        end
    end
    report(changed >= 3, string.format("성이 생성되어 표본 %d/%d 지점이 변함", changed, #probes))

    ok = run_command("undo_last", "")
    report(ok == true, "성곽 undo_last 성공")
    local after_undo = sample()
    local same = true
    for i = 1, #probes do
        if after_undo[i] ~= before[i] then
            same = false
        end
    end
    report(same, "undo_last 로 성곽 표본 지점이 원래대로 복구")
    report(count_air_in_strip(GATE_STRIPS.s) ~= GATE_OPEN_CELLS, "undo 후 성문 통로가 남아 있지 않음")

    -- 네 방향: 지정한 쪽에만 성문이 열려야 한다
    for _, facing in ipairs({ "n", "e", "s", "w" }) do
        local label = "성곽 " .. facing
        reset_flat_ground()
        started = core.get_us_time()
        ok = run_command("spawn_castle", facing)
        elapsed_ms = (core.get_us_time() - started) / 1000
        report(ok == true, label .. " 생성 성공")
        report(elapsed_ms < CASTLE_TIME_LIMIT_MS, string.format("%s 1초 이내 (%.0f ms)", label, elapsed_ms))
        check_gate_only_on(facing, label)
        check_torches_attach_to_walls(label)
        check_entrance(label)
        report(node_name_at(CASTLE_ORIGIN.x + 19, CASTLE_ORIGIN.y + 25, CASTLE_ORIGIN.z + 19) == "air",
            label .. ": 높이 25 위는 비어 있음 (범위 밖 쓰기 없음)")
        report(node_name_at(CASTLE_ORIGIN.x - 1, CASTLE_ORIGIN.y + 5, CASTLE_ORIGIN.z + 19) == "air",
            label .. ": 발자국 밖(서쪽 1칸)은 건드리지 않음")
    end

    -- 인자 없이: 성문이 플레이어(남쪽, -z 방향)를 향한다
    reset_flat_ground()
    ok = run_command("spawn_castle", "")
    report(ok == true, "spawn_castle 인자 없음 성공")
    check_gate_only_on("s", "성곽 기본(플레이어 쪽)")

    -- 플레이어가 동쪽을 보면 성이 동쪽 20칸 앞에 생긴다 (yaw = -pi/2 -> +x)
    player_yaw = -math.pi / 2
    reset_flat_ground()
    ok, message = run_command("spawn_castle", "w")
    report(ok == true, "동쪽을 보고 spawn_castle w 성공")
    core.log("action", "[SELFTEST] 동쪽 spawn_castle 출력: " .. tostring(message))
    -- 발자국 x 20..59, z -20..19. 서쪽 벽(x 20..22)의 성문 바깥 z=10 지점은 돌벽이어야 한다.
    report(node_name_at(21, 100, 10) == "mcl_core:stonebrick", "동쪽 전방(x=20..59)에 성곽 서쪽 벽이 생성됨")
    player_yaw = 0
end

-- /spawn_castle_qwen (ORD-012): Qwen 구현본이 명령어로 동작하고 /undo_last 로 복구되는지만 확인한다.
-- 성곽의 세부 품질 비교는 tests/compare_castles.lua 가 담당한다.
local function run_qwen_castle_tests()
    reset_flat_ground()
    local ok, message = run_command("spawn_castle_qwen", "up")
    report(ok == false and tostring(message):find("사용법", 1, true) ~= nil,
        "spawn_castle_qwen 잘못된 인자는 사용법 안내")

    -- 성 남쪽 벽의 높이 3 지점으로 생성 여부를 본다. (코너 망루와 성문에서 모두 떨어진 x+12)
    local wall_x, wall_y, wall_z = CASTLE_ORIGIN.x + 12, CASTLE_ORIGIN.y + 3, CASTLE_ORIGIN.z + 1
    local before = node_name_at(wall_x, wall_y, wall_z)

    local started = core.get_us_time()
    ok, message = run_command("spawn_castle_qwen", "s")
    local elapsed_ms = (core.get_us_time() - started) / 1000
    core.log("action", "[SELFTEST] spawn_castle_qwen s 출력: " .. tostring(message))
    report(ok == true, "spawn_castle_qwen s 성공")
    report(elapsed_ms < CASTLE_TIME_LIMIT_MS, string.format("spawn_castle_qwen 1초 이내 (%.0f ms)", elapsed_ms))
    report(node_name_at(wall_x, wall_y, wall_z) == "mcl_core:stonebrick", "Qwen 성곽 남쪽 벽이 생성됨")

    ok = run_command("undo_last", "")
    report(ok == true, "Qwen 성곽 undo_last 성공")
    report(node_name_at(wall_x, wall_y, wall_z) == before, "Qwen 성곽 undo_last 로 원래대로 복구")
end

local function run_tests()
    install_fake_player()

    -- 1) /ai_debug
    local ok, message = run_command("ai_debug", "on")
    report(ok == true, "ai_debug on 성공")
    core.log("action", "[SELFTEST] ai_debug 출력:\n" .. tostring(message))
    report(tostring(message):find("켜짐", 1, true) ~= nil, "ai_debug 상태 문구")
    ok = run_command("ai_debug", "잘못된값")
    report(ok == false, "ai_debug 잘못된 인자 거부")

    -- 2) 성곽 (M3): 4방향, 기본 방향, 인자 오류, 시간 제한, undo -- 평지 판 위에서 실행
    reset_flat_ground()
    run_castle_tests()
    run_qwen_castle_tests()

    -- 2-2) 지면 보정 (M4, FR-5) 과 결정적 배치 격자 (FR-6)
    local env = { report = report, run_command = run_command, node_name_at = node_name_at,
        set_player_position = set_player_position }
    if ground_adjust_enabled then
        terrain_scenarios.run_ground_adjust(env)
    else
        local ok_flat, flat_message = run_command("spawn_castle", "s")
        report(ok_flat == true and tostring(flat_message):find("꺼짐", 1, true) ~= nil,
            "지면 보정 끔 모드: 성공하고 메시지에 '꺼짐' 안내")
        run_command("undo_last", "")
    end
    terrain_scenarios.run_grid_checks(env)
    player_position.x, player_position.y, player_position.z = 0, 100, 0

    -- 2-1) 아직 구현되지 않은 명령어는 안내만 하고 크래시하지 않는다
    ok, message = run_command("spawn_dungeon", "")
    report(ok == false and tostring(message):find("M6", 1, true) ~= nil, "spawn_dungeon 미구현 안내")

    -- 3) /test_geometry -> 노드 확인 -> /undo_last 복구 확인
    local probe_points = {
        { 4, 101, 4 },   -- fill_box 로 만든 돌 정육면체 안
        { 10, 99, 10 },  -- 바닥 판
        { 88, 104, 8 },  -- 유리 구 중심
        { 60, 100, 7 },  -- 아치 통로(비어 있어야 함)
        { 58, 100, 7 },  -- 아치 통로 바로 옆 벽 안쪽 가장자리(통로)
        { 56, 100, 7 },  -- 아치 왼쪽 벽(석재 벽돌)
    }
    local before = {}
    for i, point in ipairs(probe_points) do
        before[i] = node_name_at(point[1], point[2], point[3])
    end

    ok, message = run_command("test_geometry", "")
    report(ok == true, "test_geometry 성공")
    core.log("action", "[SELFTEST] test_geometry 출력: " .. tostring(message))

    report(node_name_at(4, 101, 4) == "mcl_core:stone", "정육면체 = mcl_core:stone")
    report(node_name_at(10, 99, 10) == "mcl_core:stonebrick", "바닥 판 = mcl_core:stonebrick")
    report(node_name_at(88, 104, 8) == "mcl_core:glass", "구 중심 = mcl_core:glass")
    report(node_name_at(60, 100, 7) == "air", "아치 통로 중앙은 공기")
    report(node_name_at(56, 100, 7) == "mcl_core:stonebrick", "아치 왼쪽 벽 = stonebrick")

    ok = run_command("undo_last", "")
    report(ok == true, "undo_last 성공")
    local restored = true
    for i, point in ipairs(probe_points) do
        if node_name_at(point[1], point[2], point[3]) ~= before[i] then
            restored = false
        end
    end
    report(restored, "undo_last 로 6개 지점이 원래대로 복구")

    ok = run_command("undo_last", "")
    report(ok == false, "undo_last 두 번째는 되돌릴 작업 없음")

    -- 4) /clear_area 검증
    ok = run_command("clear_area", "abc")
    report(ok == false, "clear_area 숫자 아님 거부")
    ok = run_command("clear_area", "99999")
    report(ok == false, "clear_area 상한 초과 거부")
    ok = run_command("test_geometry", "")
    report(ok == true, "test_geometry 재실행")
    ok, message = run_command("clear_area", "3")
    report(ok == true, "clear_area 3 성공")
    core.log("action", "[SELFTEST] clear_area 출력: " .. tostring(message))
    report(node_name_at(0, 100, 0) == "air", "clear_area 중심은 공기")

    finish()
end

core.register_on_mods_loaded(function()
    core.after(FAILSAFE_SECONDS, function()
        report(false, "제한 시간 초과 (emerge 또는 테스트 지연)")
        finish()
    end)
    core.after(1, function()
        core.log("action", "[SELFTEST] 영역 생성 대기 중")
        core.emerge_area(EMERGE_MIN, EMERGE_MAX, function(_, _, calls_remaining)
            if calls_remaining == 0 then
                local ok, err = pcall(run_tests)
                if not ok then
                    report(false, "테스트 실행 중 예외: " .. tostring(err))
                    finish()
                end
            end
        end)
    end)
end)
