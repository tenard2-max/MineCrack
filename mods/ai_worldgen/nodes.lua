-- nodes.lua
-- 노드 별칭 -> content id 캐시와 폴백 처리 (FR-2).
-- 코드 어디서든 노드는 `ids.stone` 처럼 별칭으로만 참조한다. 실제 노드 이름은 이 파일에서만 관리한다.
--
-- 이름은 VoxeLibre 0.93 소스(register_node / 등록 헬퍼)에서 직접 확인했다. (tools/verify_nodes.py 참고)
--   * 문은 아이템 이름(mcl_doors:wooden_door)과 설치되는 노드 이름이 다르다. 아래 _b_1(아랫부분), _t_1(윗부분).
--   * 벽 횃불은 floor 횃불과 다른 노드(mcl_torches:torch_wall)이다.
--   * 판자는 mcl_core:planks 가 아니라 mcl_core:wood 이다.

-- 모듈 로더: Luanti 에서는 init.lua 가 import 함수를 넘겨주고, 단위 테스트에서는 require 를 쓴다.
local import = type((...)) == "function" and (...) or require
local log = import("log")

local nodes = {}

-- { 별칭, 1순위 노드, 폴백... }
-- 폴백은 "다른 별칭" 또는 "실제 노드 이름" 모두 가능하다. 끝에는 항상 별칭 air 가 오게 해서 크래시를 막는다.
local ALIAS_TABLE = {
    { "air",              "air" },
    { "stone",            "mcl_core:stone",              "air" },
    { "cobble",           "mcl_core:cobble",             "stone" },
    { "stonebrick",       "mcl_core:stonebrick",         "cobble" },
    { "stonebrick_mossy", "mcl_core:stonebrickmossy",    "stonebrick" },
    { "dirt",             "mcl_core:dirt",               "stone" },
    { "grass",            "mcl_core:dirt_with_grass",    "dirt" },
    { "sand",             "mcl_core:sand",               "dirt" },
    { "water",            "mcl_core:water_source",       "air" },
    { "lava",             "mcl_core:lava_source",        "air" },
    { "planks",           "mcl_core:wood",               "cobble" },
    { "glass",            "mcl_core:glass",              "air" },
    { "torch",            "mcl_torches:torch",           "air" },
    { "torch_wall",       "mcl_torches:torch_wall",      "air" },
    { "stair_stonebrick", "mcl_stairs:stair_stonebrick", "stonebrick" },
    { "slab_stonebrick",  "mcl_stairs:slab_stonebrick",  "stonebrick" },
    { "door_wood_bottom", "mcl_doors:wooden_door_b_1",   "air" },
    { "door_wood_top",    "mcl_doors:wooden_door_t_1",   "air" },
    { "chest",            "mcl_chests:chest",            "air" },
    { "spawner",          "mcl_mobspawners:spawner",     "air" },
}

nodes.ALIAS_TABLE = ALIAS_TABLE

-- 별칭 이름으로 정의를 빠르게 찾기 위한 색인
local function index_aliases(table_of_aliases)
    local index = {}
    for _, row in ipairs(table_of_aliases) do
        local candidates = {}
        for i = 2, #row do
            candidates[#candidates + 1] = row[i]
        end
        index[row[1]] = { name = row[1], candidates = candidates }
    end
    return index
end

-- 별칭 하나를 실제 노드 이름으로 해석한다. 해석 불가면 nil.
-- visiting: 순환 참조 방지용 (현재 해석 중인 별칭 집합)
local function resolve_node_name(alias_name, definitions, registered_nodes, visiting)
    local definition = definitions[alias_name]
    visiting[alias_name] = true
    for _, candidate in ipairs(definition.candidates) do
        if definitions[candidate] and not visiting[candidate] then
            local resolved = resolve_node_name(candidate, definitions, registered_nodes, visiting)
            if resolved then
                visiting[alias_name] = nil
                return resolved
            end
        elseif registered_nodes[candidate] then
            visiting[alias_name] = nil
            return candidate
        end
    end
    visiting[alias_name] = nil
    return nil
end

--- 별칭 표를 실제 content id 로 풀어 ids 표와 보고서를 반환한다.
-- env = {
--   registered_nodes = 노드이름 -> 정의 표 (core.registered_nodes),
--   get_content_id   = function(name) -> id,
--   warn_once        = function(key, message),
-- }
-- 반환: ids (별칭 -> content id), report
--   report = { resolved = {별칭 -> {node=, id=, fallback=bool}}, fallbacks = {문자열...} }
function nodes.build(env, alias_table)
    local definitions = index_aliases(alias_table or ALIAS_TABLE)
    local ids = {}
    local report = { resolved = {}, fallbacks = {} }
    local air_id = env.get_content_id("air")

    for _, row in ipairs(alias_table or ALIAS_TABLE) do
        local alias_name, primary = row[1], row[2]
        local node_name = resolve_node_name(alias_name, definitions, env.registered_nodes, {})
        local used_fallback = node_name ~= primary

        if not node_name then
            -- air 마저 못 찾는 비정상 상황: 공기 id 로 대체해 크래시를 막는다.
            node_name = "air"
            ids[alias_name] = air_id
        else
            ids[alias_name] = env.get_content_id(node_name)
        end

        report.resolved[alias_name] = { node = node_name, id = ids[alias_name], fallback = used_fallback }
        if used_fallback then
            local line = string.format("별칭 '%s': '%s' 없음 -> '%s' 로 대체", alias_name, primary, node_name)
            report.fallbacks[#report.fallbacks + 1] = line
            env.warn_once("node:" .. alias_name, line)
        end
    end
    return ids, report
end

-- 모드 전체에서 공유하는 ids 표. 참조가 바뀌지 않도록 init 에서 내용만 채운다.
nodes.ids = {}
nodes.report = { resolved = {}, fallbacks = {} }

--- 실제 core 환경으로 ids 를 채운다. 모든 모드가 로드된 뒤(register_on_mods_loaded)에 호출해야
-- 다른 모드가 등록한 노드를 볼 수 있다.
function nodes.init()
    local ids, report = nodes.build({
        registered_nodes = core.registered_nodes,
        get_content_id = core.get_content_id,
        warn_once = log.warn_once,
    })
    for key in pairs(nodes.ids) do
        nodes.ids[key] = nil
    end
    for key, value in pairs(ids) do
        nodes.ids[key] = value
    end
    nodes.report = report
    if #report.fallbacks == 0 then
        log.info("노드 별칭 " .. #ALIAS_TABLE .. "개를 모두 1순위 노드로 해석했습니다")
    else
        log.warn(string.format("노드 별칭 %d개 중 %d개가 폴백으로 대체되었습니다", #ALIAS_TABLE, #report.fallbacks))
    end
end

--- /ai_debug 출력용: 폴백이 사용된 별칭 목록 (없으면 빈 표)
function nodes.get_fallback_lines()
    return nodes.report.fallbacks
end

return nodes
