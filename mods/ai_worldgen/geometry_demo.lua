-- geometry_demo.lua
-- /test_geometry 명령어용 시연 장면 (M2). geometry 의 모든 헬퍼를 한 줄로 늘어놓아
-- 육안 검증(요건서 FR-3 AC)을 쉽게 한다. 순수 함수이며 ctx 버퍼에만 쓴다.

local import = type((...)) == "function" and (...) or require
local geometry = import("geometry")

local demo = {}

-- 시연 장면이 차지하는 크기 (origin 기준 상대 범위)
demo.SIZE = { x = 96, y = 18, z = 14 }

local function pos(x, y, z)
    return { x = x, y = y, z = z }
end

--- origin(장면의 최소 모서리)을 기준으로 시연 장면을 그린다.
-- ctx.ids 에 필요한 별칭: air, stone, stonebrick, cobble, planks, glass
-- 반환: { minp = {x,y,z}, maxp = {x,y,z} }
function demo.draw(ctx, origin)
    local ids = ctx.ids
    local ox, oy, oz = origin.x, origin.y, origin.z

    -- 장면 전체를 비우고 바닥 판(y = oy-1)을 깐다.
    geometry.carve_box(ctx, pos(ox, oy, oz), pos(ox + demo.SIZE.x - 1, oy + demo.SIZE.y - 1, oz + demo.SIZE.z - 1))
    geometry.fill_box(ctx, pos(ox, oy - 1, oz), pos(ox + demo.SIZE.x - 1, oy - 1, oz + demo.SIZE.z - 1), ids.stonebrick)

    -- 1) fill_box: 속이 찬 돌 정육면체 5x5x5
    geometry.fill_box(ctx, pos(ox + 1, oy, oz + 1), pos(ox + 5, oy + 4, oz + 5), ids.stone)

    -- 2) fill_hollow_box: 7x6x7, 벽 석재 벽돌, 바닥 판자, 천장 유리
    geometry.fill_hollow_box(ctx, pos(ox + 12, oy, oz + 1), pos(ox + 18, oy + 5, oz + 7),
        ids.stonebrick, ids.planks, ids.glass)

    -- 3) battlements: 뚜껑 없는 9x6x9 상자 위에 성가퀴 (step 1)
    geometry.fill_hollow_box(ctx, pos(ox + 24, oy, oz + 1), pos(ox + 32, oy + 5, oz + 9),
        ids.cobble, ids.cobble, ids.air)
    geometry.battlements(ctx, pos(ox + 24, oy + 6, oz + 1), pos(ox + 32, oy + 6, oz + 9), ids.cobble, 1)

    -- 4) cylinder_tower + spiral_stair: 반지름 5 탑 안에 반지름 3 나선 계단
    local tower_center = pos(ox + 44, oy, oz + 6)
    geometry.cylinder_tower(ctx, tower_center, 5, oy, oy + 15, ids.stonebrick, { floor_id = ids.planks })
    geometry.spiral_stair(ctx, tower_center, 3, oy + 1, oy + 14, ids.planks, ids.stone)

    -- 5) arch: 9x8x2 벽에 폭 5, 높이 6 아치 통로
    geometry.fill_box(ctx, pos(ox + 54, oy, oz + 5), pos(ox + 62, oy + 7, oz + 6), ids.stonebrick)
    geometry.arch(ctx, pos(ox + 56, oy, oz + 5), pos(ox + 60, oy + 5, oz + 6), "x", ids.air)

    -- 6) pyramid_roof: 7x4x7 방 위의 계단식 지붕
    geometry.fill_hollow_box(ctx, pos(ox + 68, oy, oz + 1), pos(ox + 74, oy + 3, oz + 7),
        ids.stonebrick, ids.planks, ids.stonebrick)
    geometry.pyramid_roof(ctx, pos(ox + 68, oy + 4, oz + 1), pos(ox + 74, oy + 4, oz + 7), ids.planks)

    -- 7) fill_sphere: 반지름 4 유리 구
    geometry.fill_sphere(ctx, pos(ox + 86, oy + 4, oz + 6), 4, ids.glass)

    return {
        minp = pos(ox, oy - 1, oz),
        maxp = pos(ox + demo.SIZE.x - 1, oy + demo.SIZE.y - 1, oz + demo.SIZE.z - 1),
    }
end

return demo
