-- tests/test_config.lua
-- config.lua 의 기본값, 범위 보정, 잘못된 입력 처리 검증 (FR-10).

local helpers = require("helpers")
helpers.install_fake_core()
local config = require("config")

local assert_equal = helpers.assert_equal
local assert_true = helpers.assert_true

local function load_with(values)
    local warnings = {}
    local result = config._load_from(helpers.new_fake_settings(values), function(message)
        warnings[#warnings + 1] = message
    end)
    return result, warnings
end

local tests = {}

function tests.defaults_are_conservative()
    local result, warnings = load_with({})
    assert_equal(result.castle_density, 0.05, "성 밀도 기본 5%")
    assert_equal(result.region_size, 256, "구역 256")
    assert_equal(result.max_slope, 6, "경사 6")
    assert_equal(result.enable_mapgen, false, "자동 배치는 기본 꺼짐")
    assert_equal(result.max_clear_radius, 64, "clear_area 상한 64")
    assert_equal(#warnings, 0, "기본값에서는 경고 없음")
end

function tests.values_are_read_from_settings()
    local result = load_with({
        ["ai_worldgen.castle_density"] = "0.1",
        ["ai_worldgen.max_slope"] = "3",
        ["ai_worldgen.enable_mapgen"] = "true",
    })
    assert_equal(result.castle_density, 0.1, "밀도")
    assert_equal(result.max_slope, 3, "경사")
    assert_equal(result.enable_mapgen, true, "자동 배치")
end

function tests.out_of_range_values_are_clamped_with_warning()
    local result, warnings = load_with({
        ["ai_worldgen.castle_density"] = "5",
        ["ai_worldgen.max_clear_radius"] = "100000",
    })
    assert_equal(result.castle_density, 1, "밀도 상한 1")
    assert_equal(result.max_clear_radius, 128, "반경 상한 128")
    assert_equal(#warnings, 2, "보정할 때마다 경고")
end

function tests.non_numeric_value_falls_back_to_default()
    local result, warnings = load_with({ ["ai_worldgen.region_size"] = "abc" })
    assert_equal(result.region_size, 256, "기본값 사용")
    assert_equal(#warnings, 1, "경고 1건")
end

function tests.integer_settings_are_floored()
    local result = load_with({ ["ai_worldgen.max_slope"] = "6.9" })
    assert_equal(result.max_slope, 6, "정수 설정은 내림")
    assert_true(math.floor(result.region_size) == result.region_size, "정수 유지")
end

return tests
