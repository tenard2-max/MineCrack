-- tests/test_compat.lua
-- compat.lua 의 버전 해석과 on_generated 인자 정규화 검증.

local helpers = require("helpers")
local assert_equal = helpers.assert_equal
local assert_true = helpers.assert_true

local tests = {}

local function load_compat(core_overrides)
    helpers.install_fake_core(core_overrides)
    package.loaded.compat = nil
    return require("compat")
end

function tests.parse_version_handles_common_formats()
    local compat = load_compat()
    local release = compat.parse_version("5.18.0")
    assert_equal(release.major, 5, "major")
    assert_equal(release.minor, 18, "minor")
    local dev = compat.parse_version("5.10.0-dev-abcdef")
    assert_equal(dev.minor, 10, "dev 빌드의 minor")
    local short = compat.parse_version("5.9")
    assert_equal(short.minor, 9, "patch 없는 형식")
    assert_equal(compat.parse_version("이상한 문자열"), nil, "해석 불가는 nil")
    assert_equal(compat.parse_version(nil), nil, "nil 입력")
end

function tests.version_at_least_compares_major_then_minor()
    local compat = load_compat()
    local v = compat.parse_version
    assert_true(compat.version_at_least(v("5.9.0"), 5, 9), "5.9 >= 5.9")
    assert_true(compat.version_at_least(v("5.18.0"), 5, 9), "5.18 >= 5.9")
    assert_true(compat.version_at_least(v("6.0.0"), 5, 9), "6.0 >= 5.9")
    assert_true(not compat.version_at_least(v("5.8.0"), 5, 9), "5.8 < 5.9")
    assert_true(not compat.version_at_least(v("4.99.0"), 5, 9), "4.x < 5.9")
    assert_true(not compat.version_at_least(nil, 5, 9), "버전 불명은 false")
end

function tests.check_supported_accepts_new_and_rejects_old()
    local compat = load_compat({ get_version = function() return { string = "5.18.0" } end })
    assert_true(compat.check_supported(), "5.18 지원")

    compat = load_compat({ get_version = function() return { string = "5.8.0" } end })
    local supported, message = compat.check_supported()
    assert_true(not supported, "5.8 은 미지원")
    assert_true(message:find("5.8.0", 1, true) ~= nil, "메시지에 버전 포함")
end

function tests.check_supported_passes_when_version_unknown()
    local compat = load_compat()
    assert_true(compat.check_supported(), "get_version 이 없으면 통과")
end

function tests.normalize_generated_args_supports_both_signatures()
    local compat = load_compat()
    local minp, maxp = { x = 0, y = 0, z = 0 }, { x = 79, y = 79, z = 79 }

    -- 구형: (minp, maxp, blockseed)
    local vm, a, b, seed = compat.normalize_generated_args(minp, maxp, 42)
    assert_equal(vm, nil, "구형은 vmanip 없음")
    assert_equal(a, minp, "minp")
    assert_equal(b, maxp, "maxp")
    assert_equal(seed, 42, "blockseed")

    -- 신형: (vmanip, minp, maxp, blockseed). vmanip 는 userdata 이지만 테스트에서는 표 없이 문자열로 대체
    local fake_vm = "vmanip-object"
    vm, a, b, seed = compat.normalize_generated_args(fake_vm, minp, maxp, 43)
    assert_equal(vm, fake_vm, "신형 vmanip")
    assert_equal(a, minp, "minp")
    assert_equal(b, maxp, "maxp")
    assert_equal(seed, 43, "blockseed")
end

function tests.register_on_generated_forwards_normalized_args()
    local registered
    local compat = load_compat({ register_on_generated = function(callback) registered = callback end })
    local received
    compat.register_on_generated(function(...)
        received = { ... }
    end)
    local minp, maxp = { x = 1, y = 2, z = 3 }, { x = 4, y = 5, z = 6 }
    registered(minp, maxp, 9)
    assert_equal(received[1], nil, "vmanip 없음")
    assert_equal(received[2], minp, "minp 전달")
    assert_equal(received[4], 9, "blockseed 전달")
end

function tests.close_voxelmanip_is_safe_without_close_method()
    local compat = load_compat()
    compat.close_voxelmanip(nil)
    compat.close_voxelmanip({})
    local closed = false
    compat.close_voxelmanip({ close = function() closed = true end })
    assert_true(closed, "close 가 있으면 호출")
end

return tests
