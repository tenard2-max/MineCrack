-- tests/run.lua
-- 단위 테스트 실행기. 프로젝트 루트에서 실행한다:
--   lua mods/ai_worldgen/tests/run.lua
-- 종료 코드: 모두 통과하면 0, 실패가 있으면 1.

-- 이 파일 위치를 기준으로 모드 폴더와 tests 폴더를 require 경로에 등록한다.
local script_path = arg and arg[0] or "run.lua"
local tests_dir = script_path:match("^(.*)[/\\][^/\\]+$") or "."
local mod_dir = tests_dir .. "/.."
package.path = table.concat({
    tests_dir .. "/?.lua",
    mod_dir .. "/?.lua",
    package.path,
}, ";")

local TEST_MODULES = {
    "test_geometry",
    "test_transform",
    "test_placement",
    "test_structures",
    "test_ground",
    "test_approach",
    "test_grid",
    "test_chunk_seams",
    "test_nodes",
    "test_compat",
    "test_config",
}

local total, failed = 0, 0

for _, module_name in ipairs(TEST_MODULES) do
    local ok, tests = pcall(require, module_name)
    if not ok then
        total = total + 1
        failed = failed + 1
        print(string.format("[불러오기 실패] %s\n    %s", module_name, tostring(tests)))
    else
        -- 이름순으로 정렬해 실행 순서를 고정한다.
        local names = {}
        for name in pairs(tests) do
            names[#names + 1] = name
        end
        table.sort(names)
        for _, name in ipairs(names) do
            total = total + 1
            local passed, err = pcall(tests[name])
            if passed then
                print(string.format("[통과] %s.%s", module_name, name))
            else
                failed = failed + 1
                print(string.format("[실패] %s.%s\n    %s", module_name, name, tostring(err)))
            end
        end
    end
end

print(string.format("\n결과: %d개 중 %d개 통과, %d개 실패", total, total - failed, failed))
os.exit(failed == 0 and 0 or 1)
