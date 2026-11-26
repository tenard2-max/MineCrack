local import = type((...)) == "function" and (...) or require
local geometry = import("geometry")
local transform = import("transform")

local castle_module = {}

function castle_module.castle(ctx, origin, opts)
    -- 1. 옵션 검증 및 기본값 설정
    local size = opts.size or 40
    local height = opts.height or 25
    local facing = opts.facing or "s"

    if type(size) ~= "number" or size < 32 or size > 128 then
        error("size는 32에서 128 사이의 정수여야 합니다.")
    end
    if type(height) ~= "number" or height < 20 or height > 64 then
        error("height는 20에서 64 사이의 정수여야 합니다.")
    end

    local turns = transform.facing_to_turns(facing)
    if turns == nil then
        error("facing은 'n', 'e', 's', 'w' 중 하나여야 합니다.")
    end

    size = math.floor(size)
    height = math.floor(height)

    -- 2. 치수표 (Layout) 계산
    local wall_h = math.max(8, math.floor(height * 0.4))
    local tower_h = math.max(wall_h + 2, math.floor(height * 0.8))
    local keep_size = math.min(32, math.max(10, math.floor(size * 0.4)))
    local keep_off = math.floor((size - keep_size) / 2)
    local floor_h = math.floor((height - 5) / 3)
    
    local f1_y = 0
    local f2_y = floor_h
    local f3_y = floor_h * 2
    local roof_y = height - 1

    -- 3. 로컬 페인터 헬퍼 (회전 및 월드 좌표 변환)
    local function wpos(lx, ly, lz)
        local rx, rz = transform.rotate_cell(lx, lz, size, turns)
        return {x = origin.x + rx, y = origin.y + ly, z = origin.z + rz}
    end

    local function wbox(lx1, ly1, lz1, lx2, ly2, lz2)
        local rx1, rz1 = transform.rotate_cell(lx1, lz1, size, turns)
        local rx2, rz2 = transform.rotate_cell(lx2, lz2, size, turns)
        return {
            x = origin.x + math.min(rx1, rx2),
            y = origin.y + math.min(ly1, ly2),
            z = origin.z + math.min(rz1, rz2)
        }, {
            x = origin.x + math.max(rx1, rx2),
            y = origin.y + math.max(ly1, ly2),
            z = origin.z + math.max(rz1, rz2)
        }
    end

    local function fill(lx1, ly1, lz1, lx2, ly2, lz2, node_id)
        local p1, p2 = wbox(lx1, ly1, lz1, lx2, ly2, lz2)
        geometry.fill_box(ctx, p1, p2, node_id or ctx.ids.stonebrick)
    end

    -- 4. 반환용 info 초기화
    local info = {
        torches = {},
        stair_steps = {},
        floors = {origin.y + f1_y, origin.y + f2_y, origin.y + f3_y},
        layout = {
            size = size,
            height = height,
            wall_h = wall_h,
            tower_h = tower_h,
            keep_size = keep_size
        }
    }

    local function place_torch(lx, ly, lz, dx, dz)
        local rdx, rdz = transform.rotate_dir(dx, dz, turns)
        local param2 = transform.dir_to_wallmounted(rdx, rdz)
        local wp = wpos(lx, ly, lz)
        geometry.set_voxel(ctx, wp, ctx.ids.torch_wall, param2)
        table.insert(info.torches, {x = wp.x, y = wp.y, z = wp.z, param2 = param2})
    end

    -- 5. 영역 비우기 (마당 바닥 포함)
    local cp1, cp2 = wbox(0, -1, 0, size - 1, height - 1, size - 1)
    geometry.carve_box(ctx, cp1, cp2)

    -- 6. 마당 바닥
    fill(0, -1, 0, size - 1, -1, size - 1, ctx.ids.cobble)

    -- 7. 외벽 (Curtain Wall)
    -- 남쪽
    fill(0, 0, 0, size - 1, wall_h - 1, 2)
    fill(0, 0, 0, size - 1, 1, 2, ctx.ids.cobble)
    -- 북쪽
    fill(0, 0, size - 3, size - 1, wall_h - 1, size - 1)
    fill(0, 0, size - 3, size - 1, 1, size - 1, ctx.ids.cobble)
    -- 서쪽
    fill(0, 0, 0, 2, wall_h - 1, size - 1)
    fill(0, 0, 0, 2, 1, size - 1, ctx.ids.cobble)
    -- 동쪽
    fill(size - 3, 0, 0, size - 1, wall_h - 1, size - 1)
    fill(size - 3, 0, 0, size - 1, 1, size - 1, ctx.ids.cobble)

    -- 8. 코너 망루 (Corner Towers)
    local towers = {
        {lx = 2, lz = 2},
        {lx = size - 3, lz = 2},
        {lx = 2, lz = size - 3},
        {lx = size - 3, lz = size - 3}
    }
    for _, t in ipairs(towers) do
        local wc = wpos(t.lx, 0, t.lz)
        geometry.cylinder_tower(ctx, wc, 4, origin.y, origin.y + tower_h - 1, ctx.ids.stonebrick, {floor_id = ctx.ids.cobble})
        geometry.cylinder_battlements(ctx, wc, 4, origin.y + tower_h - 1, ctx.ids.stonebrick)
    end

    -- 9. 성문 (Gate)
    local gate_cx = math.floor(size / 2)
    local gate_lx1 = gate_cx - 2
    local gate_lx2 = gate_cx + 2
    -- ly=1부터 시작하여 ly=0 바닥을 보존해 단차 없음 보장
    local arch_axis = (turns % 2 == 1) and "x" or "z"
    -- [Cursor 수정 1줄] 원본은 geometry.arch(ctx, wbox(...), arch_axis, ...) 로 호출했다.
    -- wbox 는 값 2개(p1, p2)를 돌려주지만 인자 중간에 쓰면 Lua 가 첫 값만 남겨, arch 가 항상 에러를 냈다.
    local gate_p1, gate_p2 = wbox(gate_lx1, 1, 0, gate_lx2, 6, 2)
    geometry.arch(ctx, gate_p1, gate_p2, arch_axis, ctx.ids.air)
    
    local gate_wp = wpos(gate_cx, 0, 1)
    info.gate = {x = gate_wp.x, y = gate_wp.y, z = gate_wp.z, param2 = 0}

    -- 10. 중앙 성채 (Keep)
    local kx1 = keep_off
    local kx2 = keep_off + keep_size - 1
    local kz1 = keep_off
    local kz2 = keep_off + keep_size - 1

    -- 성채 바닥
    fill(kx1, f1_y, kz1, kx2, f1_y, kz2, ctx.ids.planks)
    fill(kx1, f2_y, kz1, kx2, f2_y, kz2, ctx.ids.planks)
    fill(kx1, f3_y, kz1, kx2, f3_y, kz2, ctx.ids.planks)

    -- 성채 벽
    fill(kx1, 0, kz1, kx2, roof_y, kz1 + 1)       -- 남
    fill(kx1, 0, kz2 - 1, kx2, roof_y, kz2)       -- 북
    fill(kx1, 0, kz1, kx1 + 1, roof_y, kz2)       -- 서
    fill(kx2 - 1, 0, kz1, kx2, roof_y, kz2)       -- 동

    -- 성채 출입구 (남쪽 면)
    local k_cx = math.floor((kx1 + kx2) / 2)
    fill(k_cx - 1, 0, kz1, k_cx + 1, 3, kz1, ctx.ids.air)
    local door_wp = wpos(k_cx, 0, kz1)
    -- 표준 방향에서 남쪽(-z)을 바라보므로 facedir 2 (-z)
    geometry.set_voxel(ctx, door_wp, ctx.ids.door_wood_bottom, 2)
    geometry.set_voxel(ctx, wpos(k_cx, 1, kz1), ctx.ids.door_wood_top, 2)

    -- 11. 내부 나선 계단
    local stair_lx = kx1 + 2
    local stair_lz = kz1 + 2
    local stair_wc = wpos(stair_lx, 0, stair_lz)
    local sa = transform.rotate_angle(0, turns)

    -- 층별 바닥에 계단 개구부(3x3) 확보
    fill(stair_lx - 1, f1_y, stair_lz - 1, stair_lx + 1, f1_y, stair_lz + 1, ctx.ids.air)
    fill(stair_lx - 1, f2_y, stair_lz - 1, stair_lx + 1, f2_y, stair_lz + 1, ctx.ids.air)

    local _, steps = geometry.spiral_stair(ctx, stair_wc, 2, origin.y + f1_y, origin.y + f3_y, ctx.ids.stair_stonebrick, ctx.ids.stonebrick, {start_angle = sa, clockwise = true})
    info.stair_steps = steps or {}

    -- 계단 머리 위 2칸 공기 보장
    for _, step in ipairs(info.stair_steps) do
        geometry.set_voxel(ctx, {x = step.x, y = step.y + 1, z = step.z}, ctx.ids.air)
        geometry.set_voxel(ctx, {x = step.x, y = step.y + 2, z = step.z}, ctx.ids.air)
    end

    -- 12. 창문 (Glass)
    local k_cz = math.floor((kz1 + kz2) / 2)
    for ly = 4, roof_y - 2, 4 do
        geometry.set_voxel(ctx, wpos(k_cx, ly, kz1), ctx.ids.glass)
        geometry.set_voxel(ctx, wpos(k_cx, ly, kz2), ctx.ids.glass)
        geometry.set_voxel(ctx, wpos(kx1, ly, k_cz), ctx.ids.glass)
        geometry.set_voxel(ctx, wpos(kx2, ly, k_cz), ctx.ids.glass)
    end

    for _, t in ipairs(towers) do
        for ly = 4, tower_h - 2, 4 do
            geometry.set_voxel(ctx, wpos(t.lx + 2, ly, t.lz), ctx.ids.glass)
            geometry.set_voxel(ctx, wpos(t.lx - 2, ly, t.lz), ctx.ids.glass)
            geometry.set_voxel(ctx, wpos(t.lx, ly, t.lz + 2), ctx.ids.glass)
            geometry.set_voxel(ctx, wpos(t.lx, ly, t.lz - 2), ctx.ids.glass)
        end
    end

    -- 13. 횃불 배치 (벽 안쪽 빈 칸, 벽을 향하도록)
    -- 성채 내부 남벽
    place_torch(k_cx, 2, kz1 + 2, 0, -1)
    place_torch(k_cx, f2_y + 2, kz1 + 2, 0, -1)
    place_torch(k_cx, f3_y + 2, kz1 + 2, 0, -1)
    -- 마당 성문 옆 남벽 내측 (벽 두께가 0..2이므로 내측 공기 칸은 lz=3)
    place_torch(gate_cx - 3, 4, 3, 0, -1)
    place_torch(gate_cx + 3, 4, 3, 0, -1)

    -- 14. 성가퀴 (Battlements)
    local bw_p1, bw_p2 = wbox(0, wall_h - 1, 0, size - 1, wall_h - 1, size - 1)
    geometry.battlements(ctx, bw_p1, bw_p2, ctx.ids.stonebrick, 2)

    local kr_p1, kr_p2 = wbox(kx1, roof_y, kz1, kx2, roof_y, kz2)
    geometry.battlements(ctx, kr_p1, kr_p2, ctx.ids.stonebrick, 2)

    -- 15. 최종 범위 계산 (회전 후에도 정사각 발자국 경계는 불변)
    local minp = {x = origin.x, y = origin.y - 1, z = origin.z}
    local maxp = {x = origin.x + size - 1, y = origin.y + height - 1, z = origin.z + size - 1}

    return {
        minp = minp,
        maxp = maxp,
        info = info
    }
end

return castle_module