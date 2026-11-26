-- commands.lua
-- 채팅 명령어 (FR-7)와 VoxelManip 공통 래퍼 with_voxelmanip.
-- 모든 명령어는 server 권한이 필요하고, 내부 오류가 나도 모드 전체가 멈추지 않도록 pcall 로 감싼다.

local import = type((...)) == "function" and (...) or require
local config = import("config")
local log = import("log")
local nodes = import("nodes")
local geometry = import("geometry")
local geometry_demo = import("geometry_demo")
local structures = import("structures")
local castle_qwen = import("castle_qwen") -- Qwen4-Max 가 작성한 성곽 (ORD-012, 기준본과 비교용)
local placement = import("placement")
local terrain = import("terrain")
local transform = import("transform")

local commands = {}

local PROTECTION_SAMPLE_STEP = 16 -- 보호 구역 검사 간격(노드)
local CASTLE_DISTANCE_AHEAD = 20  -- /spawn_castle: 성의 가장 가까운 변이 플레이어 앞 몇 칸에 올지
local COMMAND_TIME_BUDGET_MS = 1000 -- 요건서 FR-7 AC: 명령어 1초 이내

-- 마지막 작업 직전 상태 1회분 (/undo_last 용)
local last_backup = nil

--------------------------------------------------------------------------------
-- 공통 도우미
--------------------------------------------------------------------------------

local function sort_corners(p1, p2)
    local minp = { x = math.min(p1.x, p2.x), y = math.min(p1.y, p2.y), z = math.min(p1.z, p2.z) }
    local maxp = { x = math.max(p1.x, p2.x), y = math.max(p1.y, p2.y), z = math.max(p1.z, p2.z) }
    return minp, maxp
end

local function box_volume(minp, maxp)
    return (maxp.x - minp.x + 1) * (maxp.y - minp.y + 1) * (maxp.z - minp.z + 1)
end

local function copy_array(source, count)
    local copy = {}
    for i = 1, count do
        copy[i] = source[i]
    end
    return copy
end

local function round_position(position)
    return {
        x = math.floor(position.x + 0.5),
        y = math.floor(position.y + 0.5),
        z = math.floor(position.z + 0.5),
    }
end

-- 위치에서 결정적 난수 시드를 만든다. (같은 위치 -> 같은 결과, math.random 사용 금지)
local function position_seed(position)
    local mixed = position.x * 73856093 + position.y * 83492791 + position.z * 19349663 + config.seed_offset
    return mixed % 2147483647
end

-- 영역 안에 보호 구역이 있는지 듬성듬성 표본 검사한다. (protection_bypass 권한자는 통과)
local function is_region_protected(minp, maxp, player_name)
    if player_name and core.check_player_privs(player_name, { protection_bypass = true }) then
        return false
    end
    local function sample_axis(lower, upper)
        local values = {}
        for value = lower, upper, PROTECTION_SAMPLE_STEP do
            values[#values + 1] = value
        end
        if values[#values] ~= upper then
            values[#values + 1] = upper
        end
        return values
    end
    for _, x in ipairs(sample_axis(minp.x, maxp.x)) do
        for _, y in ipairs(sample_axis(minp.y, maxp.y)) do
            for _, z in ipairs(sample_axis(minp.z, maxp.z)) do
                if core.is_protected({ x = x, y = y, z = z }, player_name or "") then
                    return true
                end
            end
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- with_voxelmanip: VoxelManip 생성 -> 버퍼 작업 -> 기록 (요건서 3.1, FR-7)
--------------------------------------------------------------------------------

--- p1~p2 영역을 읽어 build_fn(ctx) 으로 버퍼를 수정한 뒤 맵에 기록한다.
-- 맵 생성 콜백이 아닌 곳(채팅 명령어 등)에서 쓰는 래퍼이다.
--   * 작업 전 상태(data, param2)를 1회분 백업한다. (/undo_last)
--   * build_fn 에서 에러가 나면 맵에는 아무것도 기록하지 않는다.
--   * build_fn 이 `nil, 사유` 를 반환하면 "거부" 이다: 맵에 기록하지 않고 백업도 갱신하지 않으며 false, 사유 를 돌려준다.
--     (예: 지면 보정에서 경사가 너무 가파른 경우)
--   * 조명은 write_to_map(true) 가 자동 계산한다. (calc_lighting 은 맵젠 VoxelManip 전용이라 쓰지 않는다)
-- options = { player_name = 보호 구역 검사 대상, seed = 난수 시드, skip_backup = true 면 백업 생략 }
-- 반환: true, { elapsed_ms = 숫자, emerged_min = pos, emerged_max = pos, result = build_fn 반환값 }
--       false, 실패 이유(문자열)
function commands.with_voxelmanip(p1, p2, build_fn, options)
    options = options or {}
    local minp, maxp = sort_corners(p1, p2)

    local volume = box_volume(minp, maxp)
    if volume > config.max_area_nodes then
        return false, string.format("영역이 너무 큽니다 (%d 노드, 상한 %d)", volume, config.max_area_nodes)
    end
    if is_region_protected(minp, maxp, options.player_name) then
        return false, "보호 구역이 포함되어 있어 작업할 수 없습니다"
    end

    local started_at = core.get_us_time()
    local vm = core.get_voxel_manip(minp, maxp)
    local emerged_min, emerged_max = vm:get_emerged_area()
    local area = VoxelArea:new({ MinEdge = emerged_min, MaxEdge = emerged_max })
    local count = area:getVolume()

    local data = vm:get_data()
    local param2 = vm:get_param2_data()

    local ctx = {
        area = area,
        data = data,
        param2 = param2,
        ids = nodes.ids,
        rng = PcgRandom(options.seed or position_seed(minp)),
    }

    -- 실패해도 되돌릴 수 있도록 먼저 백업한다. (성공이 확정되면 last_backup 으로 승격)
    local backup
    if not options.skip_backup then
        backup = { minp = emerged_min, maxp = emerged_max, data = copy_array(data, count),
            param2 = copy_array(param2, count) }
    end

    local ok, result, reject_reason = pcall(build_fn, ctx)
    if not ok then
        log.error("작업 중 오류, 맵은 변경되지 않았습니다: " .. tostring(result))
        return false, "내부 오류: " .. tostring(result)
    end
    if result == nil and reject_reason ~= nil then
        log.debug("작업 거부, 맵은 변경되지 않았습니다: " .. tostring(reject_reason))
        return false, tostring(reject_reason)
    end

    vm:set_data(ctx.data)
    vm:set_param2_data(ctx.param2)
    vm:write_to_map(true)
    vm:update_liquids()

    if backup then
        last_backup = backup
    end

    local elapsed_ms = (core.get_us_time() - started_at) / 1000
    log.debug(string.format("with_voxelmanip: %d 노드 처리, %.1f ms", count, elapsed_ms))
    return true, { elapsed_ms = elapsed_ms, emerged_min = emerged_min, emerged_max = emerged_max, result = result }
end

--- 마지막 with_voxelmanip 작업 직전 상태로 복구한다. 반환: true, 소요 ms | false, 이유
function commands.restore_last_backup()
    if not last_backup then
        return false, "되돌릴 작업이 없습니다"
    end
    local backup = last_backup
    last_backup = nil -- 복구는 1회만 가능

    local started_at = core.get_us_time()
    local vm = core.get_voxel_manip(backup.minp, backup.maxp)
    vm:set_data(backup.data)
    vm:set_param2_data(backup.param2)
    vm:write_to_map(true)
    vm:update_liquids()
    return true, (core.get_us_time() - started_at) / 1000
end

--------------------------------------------------------------------------------
-- 명령어 구현
--------------------------------------------------------------------------------

-- 플레이어 발밑 위치(정수)를 가져온다. 콘솔 등 플레이어가 없으면 nil, 안내 문구.
local function get_player_position(name)
    local player = core.get_player_by_name(name)
    if not player then
        return nil, "플레이어만 사용할 수 있는 명령어입니다"
    end
    return round_position(player:get_pos())
end

local function command_ai_debug(_, param)
    param = param:lower():match("^%s*(%S*)")
    if param == "on" or param == "off" then
        log.set_debug(param == "on")
    elseif param ~= "" then
        return false, "사용법: /ai_debug [on|off]"
    end

    local lines = { "ai_worldgen 디버그: " .. (log.debug_enabled and "켜짐" or "꺼짐") }
    local fallbacks = nodes.get_fallback_lines()
    if #fallbacks == 0 then
        lines[#lines + 1] = "노드 폴백: 없음 (모든 별칭이 1순위 노드로 해석됨)"
    else
        lines[#lines + 1] = "노드 폴백 " .. #fallbacks .. "건:"
        for _, line in ipairs(fallbacks) do
            lines[#lines + 1] = "  - " .. line
        end
    end
    return true, table.concat(lines, "\n")
end

local function command_clear_area(name, param)
    local radius = tonumber(param)
    if not radius or radius < 1 or radius ~= math.floor(radius) then
        return false, "사용법: /clear_area <반경(1~" .. config.max_clear_radius .. ")>"
    end
    if radius > config.max_clear_radius then
        return false, "반경 상한(" .. config.max_clear_radius .. ")을 넘었습니다"
    end
    local center, message = get_player_position(name)
    if not center then
        return false, message
    end

    local ok, result = commands.with_voxelmanip(
        { x = center.x - radius, y = center.y - radius, z = center.z - radius },
        { x = center.x + radius, y = center.y + radius, z = center.z + radius },
        function(ctx)
            return geometry.fill_sphere(ctx, center, radius, ctx.ids.air)
        end,
        { player_name = name })
    if not ok then
        return false, result
    end
    return true, string.format("반경 %d 구를 비웠습니다 (%d 노드, %.0f ms). 되돌리기: /undo_last",
        radius, result.result, result.elapsed_ms)
end

local function command_undo_last()
    local ok, result = commands.restore_last_backup()
    if not ok then
        return false, result
    end
    return true, string.format("마지막 작업을 되돌렸습니다 (%.0f ms)", result)
end

local function command_test_geometry(name)
    local player_position, message = get_player_position(name)
    if not player_position then
        return false, message
    end
    -- 플레이어 앞(+x, +z 쪽)에 장면의 최소 모서리를 둔다.
    local origin = { x = player_position.x + 2, y = player_position.y, z = player_position.z + 2 }
    local size = geometry_demo.SIZE
    local ok, result = commands.with_voxelmanip(
        { x = origin.x, y = origin.y - 1, z = origin.z },
        { x = origin.x + size.x - 1, y = origin.y + size.y - 1, z = origin.z + size.z - 1 },
        function(ctx)
            return geometry_demo.draw(ctx, origin)
        end,
        { player_name = name })
    if not ok then
        return false, result
    end
    return true, string.format(
        "기하 시연을 (%d,%d,%d) 에서 +x 방향으로 생성했습니다 (%.0f ms). "
        .. "왼쪽부터: 상자, 속 빈 상자, 성가퀴, 탑+나선계단, 아치, 지붕, 구. 되돌리기: /undo_last",
        origin.x, origin.y, origin.z, result.elapsed_ms)
end

-- 성곽 생성 명령어를 만드는 공장 함수. 기준본(에이전트)과 Qwen 구현본이 같은 배치/검증 흐름을 쓰도록 한다.
--   command_name : 명령어 이름 (사용법 메시지에 사용)
--   label        : 사용자에게 보여줄 구현 이름
--   build_castle : function(ctx, origin, opts) -> 구조물 함수 (structures.castle 과 같은 시그니처)
--   with_gate_approach : true 면 성문 바깥 진입로(approach.lua)를 만든다. 성문 위치를 아는 기준본만 켠다. (Qwen 비교본은 그대로 둠)
-- 지면 보정(M4, FR-5): 설정 castle_ground_adjust 가 켜져 있으면(기본) 발자국의 지면 높이를 샘플링해 성의 높이를 정하고
-- 기초를 채운다. 경사/물/용암/미생성 지형이면 맵을 바꾸지 않고 사유를 돌려준다. 꺼져 있으면 M3 의 평지 가정이다.
-- 한 번의 VoxelManip 에서 샘플링, 기초, 성을 모두 처리하므로 /undo_last 가 기초까지 정확히 복구한다.
local function make_spawn_castle_command(command_name, label, build_castle, with_gate_approach)
    local usage = string.format("사용법: /%s [n|e|s|w]  (성문이 향할 방향, 생략하면 성문이 플레이어를 향함)",
        command_name)

    return function(name, param)
        local requested = param:match("^%s*(.-)%s*$")
        local requested_facing
        if requested ~= "" then
            requested_facing = transform.normalize_facing(requested)
            if not requested_facing then
                return false, usage
            end
        end

        local player = core.get_player_by_name(name)
        if not player then
            return false, "플레이어만 사용할 수 있는 명령어입니다"
        end
        local player_position = round_position(player:get_pos())
        local forward_facing, forward_dx, forward_dz = placement.cardinal_from_yaw(player:get_look_horizontal())

        local size, height = config.castle_size, config.castle_height
        local origin = placement.footprint_ahead(player_position, forward_dx, forward_dz, size, CASTLE_DISTANCE_AHEAD)
        local facing = requested_facing or placement.gate_facing_toward_player(forward_facing)

        -- 성문 진입로: 지면 보정이 켜져 있을 때만. 성문 위치는 structures.castle_layout 에서 가져온다.
        local gate_settings
        if config.castle_ground_adjust and config.castle_gate_approach and with_gate_approach then
            local layout = structures.castle_layout(size, height)
            gate_settings = { facing = facing, gate_center = layout.gate_center, half_width = layout.gate_half_width,
                max_length = config.approach_max_length }
        end

        -- 읽을 영역: 지면 보정이면 지면 샘플링, 기초, 진입로가 들어가도록 y 방향과 성문 방향으로 넓힌다.
        local read_min, read_max
        if config.castle_ground_adjust then
            read_min, read_max = placement.survey_bounds(origin, size, height, config.max_slope, gate_settings)
        else
            local flat_bounds = structures.castle_bounds(origin, size, height)
            read_min, read_max = flat_bounds.minp, flat_bounds.maxp
        end

        local ok, result = commands.with_voxelmanip(read_min, read_max, function(ctx)
            local site_origin, site = origin, nil
            if config.castle_ground_adjust then
                local reason
                site, reason = placement.level_site(ctx, origin, size, terrain.get_classifier(), {
                    max_slope = config.max_slope,
                    max_water_ratio = config.max_water_ratio,
                    reference = config.ground_reference,
                    approach = gate_settings,
                })
                if not site then
                    return nil, reason -- 거부: 맵은 바뀌지 않는다
                end
                site_origin = site.origin
            end
            build_castle(ctx, site_origin, { facing = facing, size = size, height = height })
            return { origin = site_origin, site = site }
        end, { player_name = name, seed = position_seed(origin) })
        if not ok then
            return false, result
        end

        local built = result.result
        local bounds = structures.castle_bounds(built.origin, size, height)
        local message = string.format(
            "[%s] 성곽을 (%d,%d,%d)~(%d,%d,%d) 에 생성했습니다. 성문 방향: %s, %.0f ms. 되돌리기: /undo_last",
            label, bounds.minp.x, bounds.minp.y, bounds.minp.z, bounds.maxp.x, bounds.maxp.y, bounds.maxp.z,
            facing:upper(), result.elapsed_ms)
        if built.site then
            message = message .. string.format(" (지면 y=%d 기준, 높이 편차 %d, 기초 %d 노드)",
                built.site.plan.ground_y, built.site.plan.slope, built.site.foundation_nodes)
            local gate_approach = built.site.approach
            if gate_approach and gate_approach.needed then
                message = message .. string.format(" 성문 진입로: %s 계단 %d칸 (단차 %d)",
                    gate_approach.direction == "up" and "오르막 홈" or "내리막", gate_approach.length, gate_approach.step)
            elseif gate_approach then
                message = message .. " 성문 진입로: 단차가 작아 불필요"
            end
        else
            message = message .. " (지면 보정 꺼짐: 발 높이를 바닥으로 가정)"
        end
        if result.elapsed_ms > COMMAND_TIME_BUDGET_MS then
            message = message .. " (경고: 1초 목표를 넘었습니다)"
            log.warn(string.format("%s 가 %.0f ms 걸렸습니다 (목표 %d ms)", command_name, result.elapsed_ms,
                COMMAND_TIME_BUDGET_MS))
        end
        return true, message
    end
end

-- /spawn_castle      : 에이전트 기준본 (structures.castle)
-- /spawn_castle_qwen : Qwen4-Max 구현본 (castle_qwen.castle)  -- 두 성을 나란히 비교하려고 둔다. (ORD-012)
local command_spawn_castle = make_spawn_castle_command("spawn_castle", "기준본", structures.castle, true)
local command_spawn_castle_qwen = make_spawn_castle_command("spawn_castle_qwen", "Qwen", castle_qwen.castle, false)

-- 아직 구현되지 않은 명령어는 마일스톤을 안내한다.
local function make_not_implemented(command_name, milestone)
    return function()
        return false, string.format("/%s 는 아직 구현되지 않았습니다 (%s 예정)", command_name, milestone)
    end
end

-- 명령어 함수를 pcall 로 감싼다: 내부 오류가 나도 서버가 멈추지 않고 사용자에게 안내한다.
local function make_safe(command_name, handler)
    return function(name, param)
        local ok, success, message = pcall(handler, name, param or "")
        if ok then
            return success, message
        end
        log.error(string.format("/%s 실행 중 오류: %s", command_name, tostring(success)))
        return false, "내부 오류가 발생했습니다. debug.txt 를 확인하세요."
    end
end

local COMMAND_DEFINITIONS = {
    { name = "ai_debug", params = "[on|off]", description = "ai_worldgen 디버그 로그 켜기/끄기와 상태 확인",
        handler = command_ai_debug },
    { name = "clear_area", params = "<반경>", description = "플레이어 중심 구 범위를 공기로 비우기",
        handler = command_clear_area },
    { name = "undo_last", params = "", description = "마지막 ai_worldgen 작업 직전 상태로 복구",
        handler = command_undo_last },
    { name = "test_geometry", params = "", description = "geometry 헬퍼 시연 장면 생성 (육안 검증용)",
        handler = command_test_geometry },
    { name = "spawn_castle", params = "[n|e|s|w]", description = "전방 20칸 앞에 성곽 생성 (지면 보정, 성문 방향 지정 가능)",
        handler = command_spawn_castle },
    { name = "spawn_castle_qwen", params = "[n|e|s|w]",
        description = "Qwen4-Max 가 작성한 성곽을 전방 20칸 앞에 생성 (기준본과 비교용)",
        handler = command_spawn_castle_qwen },
    { name = "spawn_dungeon", params = "[층수]", description = "발밑에 다층 던전 생성",
        handler = make_not_implemented("spawn_dungeon", "M6") },
    { name = "spawn_village", params = "[집 수]", description = "집 n채 마을 생성",
        handler = make_not_implemented("spawn_village", "M6") },
}

--- 모든 명령어를 등록한다. (모드 로드 시 한 번)
function commands.register_all()
    for _, definition in ipairs(COMMAND_DEFINITIONS) do
        core.register_chatcommand(definition.name, {
            params = definition.params,
            description = definition.description,
            privs = { server = true },
            func = make_safe(definition.name, definition.handler),
        })
    end
end

return commands
