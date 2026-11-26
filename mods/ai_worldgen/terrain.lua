-- terrain.lua
-- 지면 분류기를 실제 게임(VoxeLibre)의 노드 정의로 만든다. (core.* 에 의존하는 얇은 어댑터)
-- 순수 로직은 ground.lua 에 있고, 여기서는 "별칭에 없는 자연 지반/액체"를 노드 그룹으로 보충한다.
--
-- 근거 (VoxeLibre 0.93 nodes_base.lua, nodes_liquid.lua 의 groups 확인):
--   흙 계열   : groups.dirt (흙, 잔디, 균사체, 포드졸...), groups.soil
--   모래 계열 : groups.sand (모래, 붉은 모래), groups.sandstone (사암류)
--   돌 계열   : groups.stone (돌, 화강암/섬록암/안산암...), groups.material_stone (광석, 암반 등)
--   액체      : groups.water (물 원천/흐르는 물/강물), groups.lava
--   나무줄기(tree), 나뭇잎(leaves), 눈 덮개(snow_cover), 식물은 위 그룹이 없어 자동으로 제외된다.
--   위 그룹이 없는 자갈/점토/거친 흙은 이름으로 추가한다.

local import = type((...)) == "function" and (...) or require
local nodes = import("nodes")
local ground = import("ground")

local terrain = {}

local GROUND_GROUPS = { "dirt", "soil", "sand", "sandstone", "stone", "material_stone" }
local EXTRA_GROUND_NODE_NAMES = { "mcl_core:gravel", "mcl_core:clay", "mcl_core:coarse_dirt" }

local cached_classifier = nil

--- 지면 분류기 (처음 쓸 때 한 번 만들어 재사용). 모든 모드가 로드된 뒤에 호출해야 한다.
function terrain.get_classifier()
    if cached_classifier then
        return cached_classifier
    end

    local extras = { ignore_id = core.CONTENT_IGNORE, ground_ids = {}, water_ids = {}, lava_ids = {} }
    for name, definition in pairs(core.registered_nodes) do
        local groups = definition.groups or {}
        local id = core.get_content_id(name)
        if (groups.water or 0) > 0 then
            extras.water_ids[#extras.water_ids + 1] = id
        elseif (groups.lava or 0) > 0 then
            extras.lava_ids[#extras.lava_ids + 1] = id
        elseif definition.walkable ~= false then
            for _, group_name in ipairs(GROUND_GROUPS) do
                if (groups[group_name] or 0) > 0 then
                    extras.ground_ids[#extras.ground_ids + 1] = id
                    break
                end
            end
        end
    end
    for _, name in ipairs(EXTRA_GROUND_NODE_NAMES) do
        if core.registered_nodes[name] then
            extras.ground_ids[#extras.ground_ids + 1] = core.get_content_id(name)
        end
    end

    cached_classifier = ground.make_classifier(nodes.ids, extras)
    return cached_classifier
end

return terrain
