-- tests/test_chunk_seams.lua
-- 청크 경계 이음새 없음 증명 (FR-6 AC): "청크 조각별로 그린 결과의 합 == 한 번에 그린 결과".
-- 성은 영역 밖 쓰기를 무시(clipping)하므로, 어떤 경계로 잘라 그려도 합치면 같아야 한다.
-- 실제 Luanti 는 청크(80x80x80, 경계 -32 + 80k)마다 따로 콜백을 호출하므로 같은 상황을 흉내 낸다.

local helpers = require("helpers")
local grid = require("grid")
local structures = require("structures")

local assert_equal = helpers.assert_equal
local assert_true = helpers.assert_true

-- 한 축의 구간 나누기: 시작~끝(포함)을 cuts(각 조각이 시작하는 좌표들)로 자른 {from, to} 목록
local function split_axis(first, last, cuts)
    local boundaries = { first }
    for _, cut in ipairs(cuts) do
        if cut > first and cut <= last then
            boundaries[#boundaries + 1] = cut
        end
    end
    local ranges = {}
    for i, from in ipairs(boundaries) do
        ranges[#ranges + 1] = { from = from, to = (boundaries[i + 1] or (last + 1)) - 1 }
    end
    return ranges
end

-- 한 번에 그린 결과와 조각별로 그려 합친 결과를 비교한다.
--   window_min/max : 전체 창, cuts = { x = {...}, y = {...}, z = {...} } 조각 시작 좌표
--   draw(ctx)      : ctx 의 area 와 겹치는 모든 구조물을 그리는 함수
-- 반환: 조각 수, 같은 칸 수. 하나라도 다르면 에러.
local function assert_pieces_equal_whole(window_min, window_max, cuts, draw, label)
    local whole = helpers.new_ctx(window_min, window_max)
    draw(whole)

    local merged_data, merged_param2 = {}, {}
    for i = 1, whole.area.volume do
        merged_data[i] = helpers.ids.air
        merged_param2[i] = 0
    end

    local piece_count = 0
    for _, xr in ipairs(split_axis(window_min.x, window_max.x, cuts.x or {})) do
        for _, yr in ipairs(split_axis(window_min.y, window_max.y, cuts.y or {})) do
            for _, zr in ipairs(split_axis(window_min.z, window_max.z, cuts.z or {})) do
                piece_count = piece_count + 1
                local piece = helpers.new_ctx({ x = xr.from, y = yr.from, z = zr.from },
                    { x = xr.to, y = yr.to, z = zr.to })
                draw(piece)
                for x = xr.from, xr.to do
                    for y = yr.from, yr.to do
                        for z = zr.from, zr.to do
                            local piece_index = piece.area:index(x, y, z)
                            local whole_index = whole.area:index(x, y, z)
                            merged_data[whole_index] = piece.data[piece_index]
                            merged_param2[whole_index] = piece.param2[piece_index]
                        end
                    end
                end
            end
        end
    end

    local drawn = 0
    for i = 1, whole.area.volume do
        if whole.data[i] ~= helpers.ids.air then
            drawn = drawn + 1
        end
        if merged_data[i] ~= whole.data[i] or merged_param2[i] ~= whole.param2[i] then
            error(string.format("%s: 조각 합과 한 번에 그린 결과가 다름 (인덱스 %d, 조각 %d개)", label, i, piece_count))
        end
    end
    return piece_count, drawn
end

local tests = {}

-- 성 하나가 x, y, z 경계(80)를 모두 가로지르는 경우 (조각 8개), 4방향
function tests.castle_split_on_all_three_axes_equals_one_shot_for_every_facing()
    local window_min = { x = 50, y = 50, z = 50 }
    local window_max = { x = 129, y = 129, z = 129 }
    local origin = { x = 60, y = 70, z = 60 } -- x, z: 60..99, y: 69..94 => 80 경계를 모두 가로지름
    for _, facing in ipairs({ "s", "w", "n", "e" }) do
        local pieces, drawn = assert_pieces_equal_whole(window_min, window_max,
            { x = { 80 }, y = { 80 }, z = { 80 } }, function(ctx)
                structures.castle(ctx, origin, { facing = facing })
            end, "성 " .. facing)
        assert_equal(pieces, 8, "조각 8개")
        assert_true(drawn > 5000, "성이 실제로 그려졌음 (" .. facing .. ")")
    end
end

-- 실제 Luanti 청크 경계(-32 + 80k = 48, 128)를 따라 자르는 경우
function tests.castle_split_on_luanti_chunk_boundaries_equals_one_shot()
    local window_min = { x = 30, y = 50, z = 30 }
    local window_max = { x = 149, y = 99, z = 149 }
    local origin = { x = 40, y = 60, z = 100 } -- x 40..79 (경계 48), z 100..139 (경계 128)
    for _, facing in ipairs({ "s", "e" }) do
        local pieces = assert_pieces_equal_whole(window_min, window_max, { x = { 48, 128 }, z = { 48, 128 } },
            function(ctx)
                structures.castle(ctx, origin, { facing = facing })
            end, "청크 경계 성 " .. facing)
        assert_equal(pieces, 9, "조각 9개")
    end
end

-- 성 가장자리에서 한두 칸 떨어진 곳에 경계가 있는 경우 (경계 바로 옆의 오프바이원 오류 탐지)
function tests.cuts_one_node_away_from_castle_edges_still_match()
    local window_min = { x = 10, y = 30, z = 10 }
    local window_max = { x = 89, y = 69, z = 89 }
    local origin = { x = 20, y = 40, z = 20 } -- x, z: 20..59
    for _, edge_cut in ipairs({ 19, 20, 21, 22, 23, 58, 59, 60 }) do
        assert_pieces_equal_whole(window_min, window_max, { x = { edge_cut }, z = { edge_cut } }, function(ctx)
            structures.castle(ctx, origin, { facing = "w" })
        end, "경계 " .. edge_cut)
    end
end

-- 여러 성이 격자 계획(grid)으로 정해지고 청크마다 "자기와 겹치는 성만" 그리는 실제 흐름
function tests.grid_planned_castles_drawn_per_chunk_equal_one_shot()
    local params = {
        world_seed = 777, region_size = 64, castle_size = 32, density = 1, rng_factory = helpers.rng_factory,
    }
    local base_y = 5
    local function draw(ctx)
        local lo, hi = ctx.area.MinEdge, ctx.area.MaxEdge
        for _, plan in ipairs(grid.castles_overlapping(lo, hi, params)) do
            structures.castle(ctx, { x = plan.x, y = base_y, z = plan.z },
                { facing = plan.facing, size = plan.size, height = 20 })
        end
    end
    local pieces, drawn = assert_pieces_equal_whole({ x = 0, y = 0, z = 0 }, { x = 159, y = 29, z = 159 },
        { x = { 80 }, z = { 80 } }, draw, "격자 계획")
    assert_equal(pieces, 4, "조각 4개")
    assert_true(drawn > 20000, "성 여러 개가 그려졌음 (" .. drawn .. ")")
end

-- 청크를 그리는 순서와 무관해야 한다 (조각은 서로 독립)
function tests.drawing_order_of_pieces_does_not_matter()
    local window_min, window_max = { x = 0, y = 30, z = 0 }, { x = 99, y = 64, z = 99 }
    local function draw_pieces(order)
        local merged = helpers.new_ctx(window_min, window_max)
        local halves = { { 0, 49 }, { 50, 99 } }
        for _, key in ipairs(order) do
            local xr, zr = halves[key[1]], halves[key[2]]
            local piece = helpers.new_ctx({ x = xr[1], y = 30, z = zr[1] }, { x = xr[2], y = 64, z = zr[2] })
            structures.castle(piece, { x = 30, y = 40, z = 30 }, { facing = "n" })
            for x = xr[1], xr[2] do
                for y = 30, 64 do
                    for z = zr[1], zr[2] do
                        merged.data[merged.area:index(x, y, z)] = piece.data[piece.area:index(x, y, z)]
                    end
                end
            end
        end
        return merged
    end
    local forward = draw_pieces({ { 1, 1 }, { 2, 1 }, { 1, 2 }, { 2, 2 } })
    local backward = draw_pieces({ { 2, 2 }, { 1, 2 }, { 2, 1 }, { 1, 1 } })
    for i = 1, forward.area.volume do
        assert_equal(forward.data[i], backward.data[i], "순서와 무관 " .. i)
    end
end

return tests
