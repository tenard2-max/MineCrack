-- compat.lua
-- Luanti 버전별 API 차이를 흡수하는 유일한 장소 (요건서 3.1).
-- 다른 파일에는 버전 분기를 두지 않는다.
--
-- 확인된 차이 (lua_api.md 5.18 기준)
--   * core.register_on_generated 콜백 인자
--       메인 환경     : function(minp, maxp, blockseed)           (구버전과 동일, 청크가 이미 맵에 기록된 뒤)
--       맵젠 환경(5.9~): function(vmanip, minp, maxp, blockseed)
--     이 모드는 메인 환경에서 등록하므로 앞쪽 형태이지만, 인자 타입을 보고 두 형태를 모두 받아들인다.
--   * VoxelManip:close() 는 없는 버전이 있다. 있을 때만 호출한다.
--   * VoxelManip:calc_lighting() 은 맵젠 VoxelManip 전용이다. 명령어 쪽에서는 write_to_map(true)
--     로 조명을 자동 계산하므로, 여기서는 호출 래퍼를 제공하지 않는다.

local compat = {}

-- 지원하는 최소 버전 (요건서 3장: 5.9 이상)
compat.MIN_VERSION = { major = 5, minor = 9 }

--- 버전 문자열("5.18.0", "5.10.0-dev-abc") 을 숫자로 분해한다. 해석 실패 시 nil.
function compat.parse_version(version_string)
    if type(version_string) ~= "string" then
        return nil
    end
    local major, minor, patch = version_string:match("^(%d+)%.(%d+)%.?(%d*)")
    if not major then
        return nil
    end
    return {
        major = tonumber(major),
        minor = tonumber(minor),
        patch = tonumber(patch) or 0,
        string = version_string,
    }
end

--- 실행 중인 엔진 버전. core.get_version 이 없거나 해석이 안 되면 nil.
function compat.get_engine_version()
    if type(core.get_version) ~= "function" then
        return nil
    end
    local info = core.get_version()
    return info and compat.parse_version(info.string) or nil
end

--- version 이 major.minor 이상인지 검사한다. (nil 이면 알 수 없으므로 false)
function compat.version_at_least(version, major, minor)
    if not version then
        return false
    end
    if version.major ~= major then
        return version.major > major
    end
    return version.minor >= minor
end

--- 지원 버전인지 검사해 (지원 여부, 설명 문자열) 을 반환한다. 버전을 모르면 통과시키고 안내만 한다.
function compat.check_supported()
    local version = compat.get_engine_version()
    if not version then
        return true, "엔진 버전을 확인할 수 없어 검사를 건너뜁니다"
    end
    local supported = compat.version_at_least(version, compat.MIN_VERSION.major, compat.MIN_VERSION.minor)
    if supported then
        return true, "엔진 버전 " .. version.string
    end
    return false, string.format("엔진 버전 %s 은(는) 최소 지원 버전 %d.%d 보다 낮습니다",
        version.string, compat.MIN_VERSION.major, compat.MIN_VERSION.minor)
end

--- on_generated 인자를 (vmanip|nil, minp, maxp, blockseed) 로 정규화한다.
-- 첫 인자가 숫자 좌표 테이블(minp)이면 vmanip 없이 온 것이다.
function compat.normalize_generated_args(first, second, third, fourth)
    local first_is_position = type(first) == "table" and first.x ~= nil
    if first_is_position then
        return nil, first, second, third
    end
    return first, second, third, fourth
end

--- 맵 생성 후 처리 콜백을 등록한다. handler(vmanip|nil, minp, maxp, blockseed)
-- vmanip 가 nil 이면 core.get_mapgen_object("voxelmanip") 로 직접 얻어야 한다.
function compat.register_on_generated(handler)
    core.register_on_generated(function(...)
        handler(compat.normalize_generated_args(...))
    end)
end

--- VoxelManip 를 안전하게 해제한다. close 를 지원하지 않는 엔진에서는 아무것도 하지 않는다.
function compat.close_voxelmanip(vm)
    if vm and type(vm.close) == "function" then
        vm:close()
    end
end

return compat
