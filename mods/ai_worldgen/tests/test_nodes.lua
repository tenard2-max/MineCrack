-- tests/test_nodes.lua
-- nodes.lua 의 별칭 해석과 폴백 체인 검증 (FR-2 AC: 노드명이 틀려도 크래시 없이 로드, 누락 로그 출력).

local helpers = require("helpers")
helpers.install_fake_core()
local nodes = require("nodes")

local assert_equal = helpers.assert_equal
local assert_true = helpers.assert_true

-- 노드 이름 -> content id 를 1부터 부여하는 가짜 환경을 만든다.
local function make_env(available_node_names)
    local registered = {}
    local content_ids = {}
    local next_id = 0
    for _, name in ipairs(available_node_names) do
        registered[name] = {}
        content_ids[name] = next_id
        next_id = next_id + 1
    end
    local warnings = {}
    return {
        registered_nodes = registered,
        get_content_id = function(name)
            return content_ids[name]
        end,
        warn_once = function(key, message)
            warnings[#warnings + 1] = { key = key, message = message }
        end,
    }, warnings, content_ids
end

local tests = {}

function tests.all_primary_nodes_exist_means_no_fallback()
    local all_names = { "air" }
    for _, row in ipairs(nodes.ALIAS_TABLE) do
        all_names[#all_names + 1] = row[2]
    end
    local env, warnings, content_ids = make_env(all_names)
    local ids, report = nodes.build(env)
    assert_equal(#report.fallbacks, 0, "폴백 없음")
    assert_equal(#warnings, 0, "경고 없음")
    assert_equal(ids.stone, content_ids["mcl_core:stone"], "stone 은 1순위 노드")
    assert_equal(ids.planks, content_ids["mcl_core:wood"], "planks 는 mcl_core:wood")
end

function tests.missing_primary_falls_back_along_chain()
    -- stonebrick 이 없으면 cobble 로, cobble 도 없으면 stone 으로 대체되어야 한다.
    local env, warnings, content_ids = make_env({ "air", "mcl_core:stone" })
    local ids, report = nodes.build(env)
    assert_equal(ids.cobble, content_ids["mcl_core:stone"], "cobble -> stone")
    assert_equal(ids.stonebrick, content_ids["mcl_core:stone"], "stonebrick -> cobble -> stone")
    assert_true(report.resolved.stonebrick.fallback, "폴백 표시")
    assert_equal(report.resolved.stonebrick.node, "mcl_core:stone", "최종 노드 이름")
    assert_true(#warnings > 0, "경고가 기록되어야 함")
end

function tests.nothing_available_falls_back_to_air()
    local env, _, content_ids = make_env({ "air" })
    local ids = nodes.build(env)
    for _, row in ipairs(nodes.ALIAS_TABLE) do
        assert_equal(ids[row[1]], content_ids["air"], "별칭 " .. row[1] .. " 은 air 로 대체")
    end
end

function tests.no_crash_even_if_air_is_missing()
    -- 비정상 환경: air 도 등록되어 있지 않아도 에러 없이 끝나야 한다.
    local env = {
        registered_nodes = {},
        get_content_id = function() return 123 end,
        warn_once = function() end,
    }
    local ids = nodes.build(env)
    assert_equal(ids.stone, 123, "air id 로 대체")
end

function tests.each_alias_warns_with_unique_key()
    local env, warnings = make_env({ "air" })
    nodes.build(env)
    local seen = {}
    for _, warning in ipairs(warnings) do
        assert_true(not seen[warning.key], "중복 키: " .. warning.key)
        seen[warning.key] = true
    end
end

function tests.custom_alias_table_with_cycle_does_not_hang()
    -- 순환 참조(a -> b -> a)가 있어도 무한 루프에 빠지지 않아야 한다.
    local env, _, content_ids = make_env({ "air" })
    local ids = nodes.build(env, {
        { "air", "air" },
        { "a", "missing_a", "b" },
        { "b", "missing_b", "a", "air" },
    })
    assert_equal(ids.a, content_ids["air"], "순환을 건너뛰고 air 로")
    assert_equal(ids.b, content_ids["air"], "순환을 건너뛰고 air 로")
end

function tests.alias_table_has_no_duplicate_names()
    local seen = {}
    for _, row in ipairs(nodes.ALIAS_TABLE) do
        assert_true(not seen[row[1]], "별칭 중복: " .. row[1])
        seen[row[1]] = true
    end
    assert_true(seen.air, "air 별칭은 필수")
end

return tests
