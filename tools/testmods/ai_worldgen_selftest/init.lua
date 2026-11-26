-- ai_worldgen_selftest (개발 전용)
-- 플레이어 없이 서버만 띄운 상태에서 ai_worldgen 의 채팅 명령어 경로를 끝까지 실행해 보고,
-- 결과를 로그의 "[SELFTEST]" 줄로 남긴 뒤 서버를 종료한다.
-- 실행: tools/run_selftest.ps1

local TESTER_NAME = "selftest"
local PLAYER_POSITION = { x = 0, y = 100, z = 0 }
local EMERGE_MIN = { x = -16, y = 80, z = -16 }
local EMERGE_MAX = { x = 128, y = 130, z = 48 }
local FAILSAFE_SECONDS = 300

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

-- 가짜 플레이어: 명령어가 core.get_player_by_name 으로 위치를 읽는다.
local function install_fake_player()
    local original = core.get_player_by_name
    core.get_player_by_name = function(name)
        if name == TESTER_NAME then
            return { get_pos = function() return PLAYER_POSITION end }
        end
        return original(name)
    end
end

local function node_name_at(x, y, z)
    return core.get_node({ x = x, y = y, z = z }).name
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

    -- 2) 미구현 명령어는 안내만 하고 크래시하지 않는다
    ok, message = run_command("spawn_castle", "")
    report(ok == false and tostring(message):find("M3", 1, true) ~= nil, "spawn_castle 미구현 안내")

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
