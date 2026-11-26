-- ai_worldgen: LLM 이 작성한 블루프린트로 3D 복셀 구조물을 자동 조립하는 모드.
-- init.lua 는 모듈 로드 순서만 관리한다. (요건서 5장)
--
-- 모듈 로드 방식: Luanti 모드 환경에서는 require 를 쓸 수 없으므로, 여기서 만든 import 함수를
-- 각 모듈 파일의 첫 인자로 넘긴다. (각 모듈은 `local import = ...` 로 받는다)
-- 전역 변수를 만들지 않는다.

local modpath = core.get_modpath(core.get_current_modname())

local loaded_modules = {}

local function import(module_name)
    local module = loaded_modules[module_name]
    if module == nil then
        local chunk, load_error = loadfile(modpath .. "/" .. module_name .. ".lua")
        if not chunk then
            error("모듈 '" .. module_name .. "' 을 불러오지 못했습니다: " .. tostring(load_error))
        end
        module = chunk(import)
        loaded_modules[module_name] = module
    end
    return module
end

local log = import("log")
local compat = import("compat")
local nodes = import("nodes")
local commands = import("commands")

local supported, version_message = compat.check_supported()
if not supported then
    log.error(version_message .. " - 모드를 비활성화합니다")
    return
end
log.info("로드 중: " .. version_message)

-- 노드 id 는 모든 모드가 등록을 마친 뒤 한 번만 캐싱한다. (다른 모드의 노드를 볼 수 있어야 함)
core.register_on_mods_loaded(function()
    nodes.init()
end)

commands.register_all()
