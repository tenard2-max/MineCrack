-- log.lua
-- 모드 전용 로그 도구. 모든 메시지에 [ai_worldgen] 접두어를 붙인다.
-- debug 로그는 /ai_debug on 상태에서만 출력되고, warn_once 는 같은 키를 한 번만 출력한다.

local PREFIX = "[ai_worldgen] "

local log = {
    debug_enabled = false,
}

local warned_keys = {}

function log.info(message)
    core.log("action", PREFIX .. message)
end

function log.warn(message)
    core.log("warning", PREFIX .. message)
end

function log.error(message)
    core.log("error", PREFIX .. message)
end

--- /ai_debug on 상태일 때만 출력한다.
function log.debug(message)
    if log.debug_enabled then
        core.log("action", PREFIX .. "[debug] " .. message)
    end
end

--- 같은 key 로는 경고를 한 번만 출력한다. (폴백 노드 경고 폭주 방지)
-- 출력했으면 true, 이미 출력한 key 라서 건너뛰었으면 false.
function log.warn_once(key, message)
    if warned_keys[key] then
        return false
    end
    warned_keys[key] = true
    log.warn(message)
    return true
end

function log.set_debug(enabled)
    log.debug_enabled = enabled and true or false
end

return log
