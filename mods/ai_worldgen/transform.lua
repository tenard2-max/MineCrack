-- transform.lua
-- 블루프린트 회전용 순수 좌표/방향 변환 (게임 API 비의존).
-- 블루프린트는 "표준 방향" 하나로만 작성하고, 배치할 때 이 모듈로 좌표와 param2 를 함께 돌린다.
-- (요건서 FR-4: 블루프린트를 4벌 만들지 않는다)
--
-- 좌표계: x 는 동쪽(+), z 는 북쪽(+), y 는 위쪽. 남쪽은 -z, 서쪽은 -x.
-- 표준 방향: 성문이 남쪽(-z)을 바라본다.
-- 회전: 위에서 내려다본 시계 방향 90도 단위. turns 는 표준 방향에서 시계 방향으로 돌린 횟수.
--   남(S)=0, 서(W)=1, 북(N)=2, 동(E)=3

local transform = {}

--- 방향 문자 -> 회전 횟수
transform.FACING_TURNS = { s = 0, w = 1, n = 2, e = 3 }

--- 회전 횟수 -> 방향 문자
transform.TURNS_FACING = { [0] = "s", [1] = "w", [2] = "n", [3] = "e" }

-- 입력 별칭(영문 전체 이름, 한글 한 글자)을 한 글자 방향으로 정규화하기 위한 표
local FACING_ALIASES = {
    n = "n", north = "n", ["북"] = "n",
    e = "e", east = "e", ["동"] = "e",
    s = "s", south = "s", ["남"] = "s",
    w = "w", west = "w", ["서"] = "w",
}

--- "N", "north", "북" 같은 입력을 "n"/"e"/"s"/"w" 로 바꾼다. 알 수 없으면 nil.
function transform.normalize_facing(text)
    if type(text) ~= "string" then
        return nil
    end
    return FACING_ALIASES[text:lower():match("^%s*(.-)%s*$")]
end

--- 방향 문자 -> 회전 횟수. 알 수 없는 방향이면 nil.
function transform.facing_to_turns(facing)
    local normalized = transform.normalize_facing(facing)
    return normalized and transform.FACING_TURNS[normalized] or nil
end

--- 수평 방향 벡터(dx, dz)를 방향 문자로. 대각선이면 더 큰 축을 따른다 (같으면 x 우선).
-- 반환: "n" | "e" | "s" | "w"
function transform.dir_to_facing(dx, dz)
    if math.abs(dx) >= math.abs(dz) then
        return dx >= 0 and "e" or "w"
    end
    return dz >= 0 and "n" or "s"
end

--- 방향 문자 -> 수평 방향 벡터 dx, dz
function transform.facing_to_dir(facing)
    local normalized = transform.normalize_facing(facing)
    if normalized == "n" then return 0, 1 end
    if normalized == "e" then return 1, 0 end
    if normalized == "s" then return 0, -1 end
    if normalized == "w" then return -1, 0 end
    return nil
end

--- 정사각 발자국(한 변 size) 안의 칸 (lx, lz) 을 시계 방향으로 turns 번 돌린 칸으로 옮긴다.
-- 발자국 중심을 기준으로 도는 정수 칸 변환이다. 발자국 밖 좌표도 같은 식으로 변환된다.
-- (시계 방향 90도: (x, z) -> (z, -x), 중심 보정 후 칸 단위로는 (lx, lz) -> (lz, size-1-lx))
function transform.rotate_cell(lx, lz, size, turns)
    for _ = 1, turns % 4 do
        lx, lz = lz, (size - 1) - lx
    end
    return lx, lz
end

--- 수평 방향 벡터를 시계 방향으로 turns 번 돌린다. (x, z) -> (z, -x)
function transform.rotate_dir(dx, dz, turns)
    for _ = 1, turns % 4 do
        dx, dz = dz, -dx
    end
    return dx, dz
end

--- 각도(라디안, +x 에서 +z 쪽으로 증가)를 시계 방향으로 turns 번 돌린다.
function transform.rotate_angle(angle, turns)
    return angle - (turns % 4) * math.pi / 2
end

--------------------------------------------------------------------------------
-- param2 변환
--   facedir    : 0=+z, 1=+x, 2=-z, 3=-x   (core.dir_to_facedir 규칙)
--   wallmounted: 0=+y, 1=-y, 2=+x, 3=-x, 4=+z, 5=-z   (벽이 있는 쪽을 가리킴, core.dir_to_wallmounted 규칙)
--------------------------------------------------------------------------------

--- 수평 방향 벡터 -> facedir (0~3). 대각선이면 더 큰 축을 따른다.
function transform.dir_to_facedir(dx, dz)
    if math.abs(dx) > math.abs(dz) then
        return dx < 0 and 3 or 1
    end
    return dz < 0 and 2 or 0
end

--- 수평 방향 벡터 -> wallmounted (2~5). 대각선이면 더 큰 축을 따른다.
function transform.dir_to_wallmounted(dx, dz)
    if math.abs(dx) > math.abs(dz) then
        return dx < 0 and 3 or 2
    end
    return dz < 0 and 5 or 4
end

--- 수평 facedir(0~3)를 시계 방향으로 turns 번 돌린 값. (+z -> +x -> -z -> -x 이므로 +1 씩 증가)
-- 눕거나 뒤집힌 방향(4~23)은 이 모드에서 쓰지 않으므로 지원하지 않는다.
function transform.rotate_facedir(facedir, turns)
    if facedir < 0 or facedir > 3 then
        error("transform.rotate_facedir: 수평 facedir(0~3)만 지원합니다: " .. tostring(facedir))
    end
    return (facedir + turns) % 4
end

-- wallmounted 의 수평 값을 시계 방향 한 번 돌렸을 때의 표: +x(2)->-z(5), -z(5)->-x(3), -x(3)->+z(4), +z(4)->+x(2)
local WALLMOUNTED_CLOCKWISE = { [2] = 5, [5] = 3, [3] = 4, [4] = 2 }

--- wallmounted 값을 시계 방향으로 turns 번 돌린 값. 위/아래(0, 1)는 그대로.
function transform.rotate_wallmounted(wallmounted, turns)
    local value = wallmounted
    for _ = 1, turns % 4 do
        value = WALLMOUNTED_CLOCKWISE[value] or value
    end
    return value
end

return transform
