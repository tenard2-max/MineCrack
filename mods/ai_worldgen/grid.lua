-- grid.lua
-- 결정적 배치 격자 (요건서 FR-6, 7장). 순수 함수이며 core.* 에 의존하지 않는다.
--
-- 아이디어
--   월드를 region_size x region_size (x, z) 구역으로 나눈다. 구역마다 "성이 있는지 / 구역 안 위치 / 성문 방향"을
--   (월드 시드, 구역 좌표)만으로 계산한다. 어느 청크에서 몇 번을 계산해도 결과가 같으므로,
--   성이 여러 청크에 걸쳐도 각 청크는 같은 성을 같은 위치에 그린다. (청크 순서, 호출 횟수와 무관)
--
-- 난수: math.random 을 쓰지 않는다. rng 는 호출한 쪽이 팩토리로 주입한다.
--   게임: function(seed) return PcgRandom(seed) end      (요건서 7장: PcgRandom(seed + 구역 해시))
--   단위 테스트: tests/helpers.lua 의 결정적 대체 PRNG
--   rng 객체는 rng:next(최소, 최대) -> [최소, 최대] 범위의 정수 (PcgRandom 과 같은 형식)
--
-- 규칙 (이 규칙 때문에 인접 구역을 뒤질 필요가 없다)
--   1. 성의 발자국은 항상 자기 구역 안에 완전히 들어간다. (구역 경계에서 REGION_MARGIN 칸 이상 떨어짐)
--      => 어떤 청크와 성의 발자국이 겹치면, 그 성의 구역은 반드시 청크와 (x, z) 로 겹친다.
--      => castles_overlapping 은 청크가 걸친 구역만 검사하면 빠지는 성이 없다.
--   2. 따라서 region_size >= castle_size + 2 * REGION_MARGIN 이어야 한다. 아니면 성을 만들지 않는다.
--   3. 난수는 구역마다 항상 같은 순서(성 여부, x, z, 방향)로 4번 뽑는다. 밀도만 바꿔도 위치/방향은 그대로이다.
--
-- 한계 (M5 로 넘김): 이 파일은 (x, z) 만 정한다. 높이(y)는 지면에 따라 달라지는데, 청크마다 따로 샘플링하면
--   같은 성의 조각들이 서로 다른 기준 높이를 쓸 수 있다. 해결 방안은 grid.lua 맨 아래 주석과 DOCS 참고.

local grid = {}

local floor = math.floor
local max = math.max

-- 성 발자국과 구역 경계 사이의 최소 거리 (노드)
grid.REGION_MARGIN = 8

-- 성문 방향을 뽑는 순서 (고정, 바꾸면 기존 월드의 배치가 달라진다)
local FACINGS = { "s", "w", "n", "e" }

-- 구역 해시용 소수 (공간 해시에 흔히 쓰는 값)
local HASH_X, HASH_Z = 73856093, 19349663
local SEED_MODULUS = 2147483647
local DENSITY_SCALE = 10000 -- 밀도를 0.01% 단위 정수로 비교한다. (부동소수 비교 오차 방지)

--- 구역 좌표. 음수 좌표도 내림으로 일관되게 처리한다. (예: 구역 크기 256 에서 x=-1 -> 구역 -1)
function grid.region_of(coordinate, region_size)
    return floor(coordinate / region_size)
end

--- 구역별 난수 시드. (월드 시드, 구역 좌표)에서 결정되며 호출 순서와 무관하다.
-- 곱셈 결과가 2^53 이하의 정수여야 오차가 없으므로 시드를 먼저 줄인다.
function grid.region_seed(world_seed, region_x, region_z)
    local reduced = world_seed % SEED_MODULUS
    return (reduced + region_x * HASH_X + region_z * HASH_Z) % SEED_MODULUS
end

--- 성이 들어갈 수 있는 최소 구역 크기
function grid.min_region_size(castle_size)
    return castle_size + 2 * grid.REGION_MARGIN
end

--- 구역 하나의 계획.
-- params = { world_seed, region_size, castle_size, density(0~1), rng_factory }
-- 반환: {
--   has_castle = bool, region_x, region_z,
--   x, z = 발자국 최소 모서리 (월드 좌표),  size = castle_size,  facing = "n"|"e"|"s"|"w",
--   reason = 성을 만들 수 없는 구조적 이유(구역이 너무 작음) 또는 nil
-- }
function grid.plan_region(params, region_x, region_z)
    local region_size, castle_size = params.region_size, params.castle_size
    local margin = grid.REGION_MARGIN
    local slack = region_size - castle_size - 2 * margin -- 성을 움직일 수 있는 여유 칸 수

    -- 항상 같은 순서로 4번 뽑는다 (규칙 3). 여유가 없어도 호출 횟수는 같다.
    local rng = params.rng_factory(grid.region_seed(params.world_seed, region_x, region_z))
    local roll = rng:next(0, DENSITY_SCALE - 1)
    local offset_x = rng:next(0, max(slack, 0))
    local offset_z = rng:next(0, max(slack, 0))
    local facing = FACINGS[rng:next(1, #FACINGS)]

    local plan = {
        has_castle = false,
        region_x = region_x,
        region_z = region_z,
        x = region_x * region_size + margin + offset_x,
        z = region_z * region_size + margin + offset_z,
        size = castle_size,
        facing = facing,
    }
    if slack < 0 then
        plan.reason = string.format("구역 크기(%d)가 성 크기(%d) + 여유(%d)보다 작아 성을 만들 수 없습니다",
            region_size, castle_size, 2 * margin)
        return plan
    end
    local threshold = floor(params.density * DENSITY_SCALE + 0.5)
    plan.has_castle = roll < threshold
    return plan
end

--- (x, z) 범위와 겹치는 성 목록. y 는 보지 않는다. (청크의 y 범위 판단은 호출한 쪽 몫)
-- minp, maxp: 청크 범위 {x, y, z} (y 는 무시)
-- 반환: plan 목록 (has_castle 인 것만), 구역 z -> x 순으로 정렬되어 항상 같은 순서
function grid.castles_overlapping(minp, maxp, params)
    local region_size = params.region_size
    local first_x, last_x = grid.region_of(minp.x, region_size), grid.region_of(maxp.x, region_size)
    local first_z, last_z = grid.region_of(minp.z, region_size), grid.region_of(maxp.z, region_size)

    local castles = {}
    for region_z = first_z, last_z do
        for region_x = first_x, last_x do
            local plan = grid.plan_region(params, region_x, region_z)
            if plan.has_castle and grid.footprint_overlaps(plan, minp, maxp) then
                castles[#castles + 1] = plan
            end
        end
    end
    return castles
end

--- 성의 발자국이 (x, z) 범위와 겹치는가
function grid.footprint_overlaps(plan, minp, maxp)
    return plan.x <= maxp.x and plan.x + plan.size - 1 >= minp.x
        and plan.z <= maxp.z and plan.z + plan.size - 1 >= minp.z
end

--- 구역 좌표 범위 (디버그/테스트용): 구역의 (x, z) 최소/최대
function grid.region_bounds(region_x, region_z, region_size)
    return { x = region_x * region_size, z = region_z * region_size },
        { x = (region_x + 1) * region_size - 1, z = (region_z + 1) * region_size - 1 }
end

-- M5 로 넘기는 위험과 해결 방안 -------------------------------------------------
-- 위험: 청크 생성 콜백은 청크마다 따로 실행된다. 각 청크에서 "발자국 열의 지면 높이"를 샘플링하면
--   (1) 같은 성이 걸친 두 청크가 서로 다른 열을 보게 되어 중앙값/최저값이 달라질 수 있고,
--   (2) 아직 생성되지 않은 이웃 청크의 지형은 읽을 수 없다. (ignore)
--   그러면 성의 조각들이 서로 다른 높이에 그려져 이음새가 어긋난다.
-- 해결 방안 (M5 에서 구현):
--   성의 "기준 높이"를 청크 내용이 아니라 (월드 시드, 구역 좌표)로만 정한다.
--   예) 구역 안 성 중심 (x, z) 한 점에서 지형 높이를 결정적으로 얻는다. 맵젠이 쓰는 노이즈를 core.get_perlin 으로
--   같은 시드/설정으로 평가하거나, 중심 근처 열 몇 개를 읽을 수 있는 첫 청크에서 계산해 mod storage 에 구역 키로 저장한다.
--   이후 어느 청크에서도 저장된 기준 높이로 clipping 만 한다. (이 파일의 plan 에 y 를 추가하면 된다)
--   기준 높이를 정할 수 없는 지형(물, 급경사)이면 그 구역의 성을 "없음" 으로 확정해 저장해 일관성을 지킨다.

return grid
