-- tests/helpers.lua
-- 엔진 없이 순수 Lua 로 돌리는 단위 테스트용 도구 모음.
-- 실행: 프로젝트 루트에서 `lua mods/ai_worldgen/tests/run.lua`

local helpers = {}

-- Luanti 의 VoxelArea 와 같은 인덱스 규칙(x 연속, 1부터 시작)을 가진 모형.
local MockVoxelArea = {}
MockVoxelArea.__index = MockVoxelArea

function MockVoxelArea.new(min_edge, max_edge)
    local self = setmetatable({}, MockVoxelArea)
    self.MinEdge = { x = min_edge.x, y = min_edge.y, z = min_edge.z }
    self.MaxEdge = { x = max_edge.x, y = max_edge.y, z = max_edge.z }
    local extent_x = max_edge.x - min_edge.x + 1
    local extent_y = max_edge.y - min_edge.y + 1
    self.ystride = extent_x
    self.zstride = extent_x * extent_y
    self.volume = extent_x * extent_y * (max_edge.z - min_edge.z + 1)
    return self
end

function MockVoxelArea:index(x, y, z)
    return (z - self.MinEdge.z) * self.zstride
        + (y - self.MinEdge.y) * self.ystride
        + (x - self.MinEdge.x) + 1
end

-- 테스트에서 쓰는 노드 id 표. 0 은 공기.
-- geometry 테스트용(stone~pillar)과 구조물(성곽) 테스트용(stonebrick~door_wood_top) 별칭을 함께 둔다.
helpers.ids = {
    air = 0, stone = 1, wall = 2, floor = 3, roof = 4, step = 5, pillar = 6,
    stonebrick = 7, cobble = 8, planks = 9, glass = 10,
    torch_wall = 11, stair_stonebrick = 12, door_wood_bottom = 13, door_wood_top = 14,
    -- 지형 테스트용 (지면 보정, FR-5)
    dirt = 15, grass = 16, sand = 17, water = 18, lava = 19, trunk = 20, leaves = 21,
    ignore = 127, -- 아직 불러오지 않은 노드 (core.CONTENT_IGNORE 에 해당)
}

--- 결정적 대체 난수 생성기 팩토리 (grid.lua 의 rng_factory 로 주입). 엔진의 PcgRandom 대신 단위 테스트에서 쓴다.
-- Park-Miller 최소 표준 난수(곱셈 48271)이며 rng:next(최소, 최대) 는 PcgRandom 과 같은 형식이다.
-- 모든 중간값이 2^53 아래 정수라 Lua 5.1(LuaJIT)과 5.4 에서 결과가 같다.
function helpers.rng_factory(seed)
    local modulus = 2147483647
    local state = seed % (modulus - 1) + 1 -- 1 .. modulus-1
    local rng = {}
    local function step()
        state = (state * 48271) % modulus
        return state
    end
    for _ = 1, 5 do -- 비슷한 시드의 첫 출력이 가까운 값이 되는 것을 줄이는 워밍업
        step()
    end
    function rng:next(lower, upper)
        return lower + step() % (upper - lower + 1)
    end
    return rng
end

--- 새 ctx 를 만든다. 버퍼는 전부 공기(0)로 초기화된다.
-- min_edge, max_edge 를 생략하면 (0,0,0)~(15,15,15) 영역.
function helpers.new_ctx(min_edge, max_edge)
    min_edge = min_edge or { x = 0, y = 0, z = 0 }
    max_edge = max_edge or { x = 15, y = 15, z = 15 }
    local area = MockVoxelArea.new(min_edge, max_edge)
    local data, param2 = {}, {}
    for i = 1, area.volume do
        data[i] = helpers.ids.air
        param2[i] = 0
    end
    return {
        area = area,
        data = data,
        param2 = param2,
        ids = helpers.ids,
    }
end

--- (x, y, z) 의 노드 id. 영역 밖이면 nil.
function helpers.get(ctx, x, y, z)
    local lo, hi = ctx.area.MinEdge, ctx.area.MaxEdge
    if x < lo.x or x > hi.x or y < lo.y or y > hi.y or z < lo.z or z > hi.z then
        return nil
    end
    return ctx.data[ctx.area:index(x, y, z)]
end

--- 버퍼에서 공기가 아닌 노드의 개수.
function helpers.count_non_air(ctx)
    local count = 0
    for i = 1, ctx.area.volume do
        if ctx.data[i] ~= helpers.ids.air then
            count = count + 1
        end
    end
    return count
end

--- 가짜 settings 객체. values 는 { ["ai_worldgen.max_slope"] = "7", ... } 형태의 문자열 표.
function helpers.new_fake_settings(values)
    values = values or {}
    local settings = {}
    function settings:get(key)
        return values[key]
    end
    function settings:get_bool(key, default)
        local raw = values[key]
        if raw == nil then
            return default
        end
        return raw == "true"
    end
    return settings
end

--- 테스트용 가짜 core 전역을 설치한다. 로그는 core.__logged 에 쌓인다.
-- log.lua, config.lua, compat.lua 가 불러올 때 core 전역이 필요하기 때문이다.
function helpers.install_fake_core(overrides)
    local logged = {}
    local fake_core = {
        __logged = logged,
        settings = helpers.new_fake_settings({}),
        log = function(level, message)
            logged[#logged + 1] = { level = level, message = message }
        end,
    }
    for key, value in pairs(overrides or {}) do
        fake_core[key] = value
    end
    _G.core = fake_core
    return fake_core
end

--- 단언: 두 값이 같아야 한다.
function helpers.assert_equal(actual, expected, message)
    if actual ~= expected then
        error(string.format("%s (기대값=%s, 실제값=%s)",
            message or "값 불일치", tostring(expected), tostring(actual)), 2)
    end
end

--- 단언: 조건이 참이어야 한다.
function helpers.assert_true(condition, message)
    if not condition then
        error(message or "조건이 거짓입니다", 2)
    end
end

--- 단언: 함수 호출이 에러를 일으켜야 한다.
function helpers.assert_error(fn, message)
    if pcall(fn) then
        error(message or "에러가 발생해야 합니다", 2)
    end
end

return helpers
