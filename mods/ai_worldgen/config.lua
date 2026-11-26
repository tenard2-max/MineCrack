-- config.lua
-- 설정값 (FR-10). core.settings 의 `ai_worldgen.*` 키를 읽고, 범위를 보정한다.
-- 값은 모드 로드 시 한 번만 읽는다. 기본값은 보수적으로 둔다.

local PREFIX = "ai_worldgen."

-- 모든 설정의 기본값, 허용 범위(min, max)를 한 곳에 모은다.
local NUMBER_SPECS = {
    castle_density  = { default = 0.05, min = 0,  max = 1 },        -- 구역당 성이 생길 확률
    region_size     = { default = 256,  min = 64, max = 4096 },     -- 결정적 배치 격자 한 변(노드)
    max_slope       = { default = 6,    min = 0,  max = 64 },       -- 허용 높이 편차
    seed_offset     = { default = 0,    min = -2147483647, max = 2147483647 },
    -- 성 크기 하한: 코너 망루 4개와 중앙 성채(나선 계단 포함)가 겹치지 않고 들어가는 최소 치수
    castle_size     = { default = 40,   min = 32, max = 128 },      -- 성 가로/세로
    castle_height   = { default = 25,   min = 20, max = 64 },       -- 성 높이 (3층 성채가 들어가는 최소)
    max_clear_radius = { default = 64,  min = 1,  max = 128 },      -- /clear_area 반경 상한
    max_area_nodes  = { default = 4000000, min = 1000, max = 64000000 }, -- 한 번에 다룰 영역 크기 상한
    -- 지면 보정(FR-5): 발자국 열 중 물속/물 위에 있는 열의 허용 비율. 해안선이 가장자리를 스치는 정도(5%)는 허용
    max_water_ratio = { default = 0.05, min = 0, max = 1 },
    -- 성문 진입로(ORD-016): 길이 상한(칸). 45도 계단이라 대략 "성문 앞 단차" 만큼 필요하다.
    approach_max_length = { default = 16, min = 4, max = 32 },
}

local BOOLEAN_SPECS = {
    enable_mapgen = { default = false },  -- 맵 생성 시 구조물 자동 배치 (M5 전까지 꺼 둠)
    castle_ground_adjust = { default = true }, -- /spawn_castle 지면 보정 (false 면 M3 의 평지 가정)
    castle_gate_approach = { default = true }, -- 성문 바깥 진입로 자동 생성 (지면 보정이 켜져 있을 때만 의미 있음)
}

-- 문자열 선택 설정: 허용 값 목록에 없으면 기본값을 쓴다.
local ENUM_SPECS = {
    -- 성의 기준 높이: 발자국 지면 높이의 중앙값(기본) 또는 최저값
    ground_reference = { default = "median", values = { "median", "min" } },
}

local function clamp(value, lower, upper)
    return math.max(lower, math.min(upper, value))
end

-- 숫자 설정 하나를 읽는다. 값이 없거나 숫자가 아니면 기본값을 쓰고, 범위를 벗어나면 보정한다.
local function read_number(name, spec, settings, warn)
    local raw = settings:get(PREFIX .. name)
    if raw == nil then
        return spec.default
    end
    local parsed = tonumber(raw)
    if parsed == nil then
        warn(string.format("설정 %s%s 값 '%s' 은(는) 숫자가 아니어서 기본값 %s 을(를) 사용합니다",
            PREFIX, name, tostring(raw), tostring(spec.default)))
        return spec.default
    end
    local clamped = clamp(parsed, spec.min, spec.max)
    if clamped ~= parsed then
        warn(string.format("설정 %s%s 값 %s 은(는) 범위(%s~%s) 밖이라 %s 로 보정합니다",
            PREFIX, name, tostring(parsed), tostring(spec.min), tostring(spec.max), tostring(clamped)))
    end
    return clamped
end

-- 선택 설정 하나를 읽는다. 공백과 대소문자는 무시하고, 허용 값이 아니면 경고 후 기본값을 쓴다.
local function read_enum(name, spec, settings, warn)
    local raw = settings:get(PREFIX .. name)
    if raw == nil then
        return spec.default
    end
    local normalized = tostring(raw):lower():match("^%s*(.-)%s*$")
    for _, allowed in ipairs(spec.values) do
        if normalized == allowed then
            return allowed
        end
    end
    warn(string.format("설정 %s%s 값 '%s' 은(는) 허용 값(%s)이 아니어서 기본값 %s 을(를) 사용합니다",
        PREFIX, name, tostring(raw), table.concat(spec.values, ", "), spec.default))
    return spec.default
end

--- settings 객체(core.settings 와 같은 get/get_bool 제공)로 설정 표를 만든다.
-- 테스트에서 가짜 settings 를 주입할 수 있도록 분리했다.
-- warn: 경고 출력 함수 (message) -> nil
local function load_from(settings, warn)
    local result = {}
    for name, spec in pairs(NUMBER_SPECS) do
        result[name] = read_number(name, spec, settings, warn)
    end
    for name, spec in pairs(BOOLEAN_SPECS) do
        result[name] = settings:get_bool(PREFIX .. name, spec.default)
    end
    for name, spec in pairs(ENUM_SPECS) do
        result[name] = read_enum(name, spec, settings, warn)
    end
    -- 정수여야 하는 값은 내림 처리한다.
    for _, name in ipairs({ "region_size", "max_slope", "castle_size", "castle_height",
            "max_clear_radius", "max_area_nodes", "seed_offset", "approach_max_length" }) do
        result[name] = math.floor(result[name])
    end
    return result
end

local config = load_from(core.settings, function(message)
    core.log("warning", "[ai_worldgen] " .. message)
end)

-- 테스트에서 접근할 수 있게 노출한다. (게임 코드에서는 사용하지 않는다)
config._load_from = load_from

return config
