-- tests/terrain_builder.lua
-- 지면 보정(FR-5) 테스트용 합성 지형 생성기. 높이 함수 하나로 언덕, 경사, 구덩이 등을 만든다.
-- 지형 구조 (위에서 아래): 풀(grass) 1칸, 흙(dirt) 3칸, 그 아래 돌(stone). 영역 아래 끝까지 채운다.

local helpers = require("helpers")

local ids = helpers.ids

local builder = {}

-- 기본 테스트 영역: 성 발자국(40x40)이 들어가고 위아래 탐색 범위(+-16)와 성 높이를 담는다.
builder.AREA_MIN = { x = 0, y = 0, z = 0 }
builder.AREA_MAX = { x = 79, y = 59, z = 79 }
-- 발자국 최소 모서리와 크기, 플레이어 발 높이(탐색 중심)
builder.FOOTPRINT_X, builder.FOOTPRINT_Z, builder.SIZE = 20, 20, 40
builder.BASE_HEIGHT = 24 -- 평지 지면 높이 (풀 블록의 y)
builder.PLAYER_Y = builder.BASE_HEIGHT + 1

--- 높이 함수 height_at(x, z) -> 지면(풀) y 로 지형을 만든다.
-- opts.water_level 이 있으면 지면이 그보다 낮은 열은 water_level 까지 물로 채운다.
-- 반환: ctx
function builder.new(height_at, opts)
    opts = opts or {}
    local ctx = helpers.new_ctx(opts.area_min or builder.AREA_MIN, opts.area_max or builder.AREA_MAX)
    local lo, hi = ctx.area.MinEdge, ctx.area.MaxEdge
    for x = lo.x, hi.x do
        for z = lo.z, hi.z do
            local top = height_at(x, z)
            for y = lo.y, math.min(top, hi.y) do
                local id = ids.stone
                if y == top then
                    id = ids.grass
                elseif y >= top - 3 then
                    id = ids.dirt
                end
                ctx.data[ctx.area:index(x, y, z)] = id
            end
            if opts.water_level and top < opts.water_level then
                for y = top + 1, math.min(opts.water_level, hi.y) do
                    ctx.data[ctx.area:index(x, y, z)] = ids.water
                end
            end
        end
    end
    return ctx
end

--- 직육면체를 id 로 채운다. (영역 안쪽만)
function builder.fill(ctx, id, x1, y1, z1, x2, y2, z2)
    local lo, hi = ctx.area.MinEdge, ctx.area.MaxEdge
    for x = math.max(x1, lo.x), math.min(x2, hi.x) do
        for y = math.max(y1, lo.y), math.min(y2, hi.y) do
            for z = math.max(z1, lo.z), math.min(z2, hi.z) do
                ctx.data[ctx.area:index(x, y, z)] = id
            end
        end
    end
end

--- 나무 한 그루: 줄기 5칸, 지면 위 4~6칸 높이에 5x5 잎 덩어리.
function builder.add_tree(ctx, x, z, ground_y)
    builder.fill(ctx, ids.trunk, x, ground_y + 1, z, x, ground_y + 5, z)
    builder.fill(ctx, ids.leaves, x - 2, ground_y + 4, z - 2, x + 2, ground_y + 6, z + 2)
    builder.fill(ctx, ids.trunk, x, ground_y + 4, z, x, ground_y + 5, z)
end

--- 버퍼 복사본 (거부 시 맵이 안 바뀌었는지 비교용)
function builder.snapshot(ctx)
    local copy = {}
    for i = 1, ctx.area.volume do
        copy[i] = ctx.data[i]
    end
    return copy
end

--- 두 스냅샷이 같은가
function builder.same(ctx, snapshot)
    for i = 1, ctx.area.volume do
        if ctx.data[i] ~= snapshot[i] then
            return false
        end
    end
    return true
end

return builder
