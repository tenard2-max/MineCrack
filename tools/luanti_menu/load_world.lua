-- [ai_worldgen:load_world BEGIN]
-- Luanti 메인 메뉴 "게임 시작" 탭의 "불러오기" 기능.
-- 월드 폴더(변환기가 만든 폴더 등)를 골라 worlds 폴더로 복사하고 목록에 바로 반영한다.
-- 이 블록은 tools/luanti_menu/patch_menu.ps1 이 tab_local.lua 에 삽입한다. 직접 편집하지 말고
-- 이 파일을 고친 뒤 patch_menu.ps1 을 다시 실행한다.

local LOAD_WORLD_DIALOG = "dlg_ai_load_world"

-- 불러오기 결과 안내문 (formspec 왼쪽 아래에 표시). 빈 문자열이면 표시하지 않는다.
local load_world_status = ""

local function normalize_path(path)
	-- 구분자를 "/" 로 통일하고 끝의 구분자를 제거한다. 비교용이다.
	return (path:gsub("\\", "/"):gsub("/+$", ""))
end

local function path_basename(path)
	return normalize_path(path):match("[^/]+$") or ""
end

local function dir_has_entry(dir, entry_name, want_dirs)
	for _, name in ipairs(core.get_dir_list(dir, want_dirs) or {}) do
		if name == entry_name then
			return true
		end
	end
	return false
end

local function find_free_world_name(worlds_dir, base_name)
	local candidate = base_name
	local suffix = 2
	while core.is_dir(worlds_dir .. DIR_DELIM .. candidate) do
		candidate = base_name .. "_" .. suffix
		suffix = suffix + 1
	end
	return candidate
end

local function read_world_gameid(world_dir)
	local world_settings = Settings(world_dir .. DIR_DELIM .. "world.mt")
	return world_settings and world_settings:get("gameid") or nil
end

-- 선택한 폴더를 검사해 문제가 있으면 안내문(문자열)을, 정상이면 nil 을 돌려준다.
local function validate_world_source(source_dir, worlds_dir)
	if not core.is_dir(source_dir) then
		return "폴더를 찾을 수 없습니다."
	end
	if dir_has_entry(source_dir, "world.mt", false) then
		local source_norm = normalize_path(source_dir):lower()
		local worlds_norm = normalize_path(worlds_dir):lower()
		if source_norm:sub(1, #worlds_norm + 1) == worlds_norm .. "/" then
			return "이미 worlds 폴더 안의 월드입니다.\n게임 아이콘 탭을 바꿔 목록을 확인하세요."
		end
		return nil
	end
	if dir_has_entry(source_dir, "level.dat", false) or dir_has_entry(source_dir, "region", true) then
		return "마인크래프트 세이브 폴더입니다.\n먼저 변환기(converter_start.bat)로 변환하세요."
	end
	return "Luanti 월드 폴더가 아닙니다. (world.mt 없음)"
end

-- 복사한 월드를 목록에서 선택하고 그 월드의 게임 탭으로 전환한다.
local function select_world_in_menu(world_name, gameid)
	menudata.worldlist:refresh()
	for raw_index, world in ipairs(menudata.worldlist:get_raw_list()) do
		if world.name == world_name then
			core.settings:set("mainmenu_last_selected_world", raw_index)
			break
		end
	end
	local game = gameid and pkgmgr.find_by_gameid(gameid)
	if game then
		apply_game(game)
		return true
	end
	return false
end

local function import_world(source_dir)
	local worlds_dir = core.get_user_path() .. DIR_DELIM .. "worlds"
	local problem = validate_world_source(source_dir, worlds_dir)
	if problem then
		load_world_status = problem
		return
	end

	local target_name = find_free_world_name(worlds_dir, path_basename(source_dir))
	local target_dir = worlds_dir .. DIR_DELIM .. target_name
	-- keep_source=true: 원본은 지우지 않는다.
	if not core.copy_dir(source_dir, target_dir, true) then
		core.delete_dir(target_dir)
		load_world_status = "복사에 실패했습니다. 디스크 공간과 권한을 확인하세요."
		return
	end

	local gameid = read_world_gameid(target_dir)
	local game_switched = select_world_in_menu(target_name, gameid)
	if game_switched then
		load_world_status = "불러옴: " .. target_name
	else
		load_world_status = "불러왔지만 게임 '" .. tostring(gameid) .. "' 이(가) 설치되어 있지 않습니다."
	end
end

local function load_world_formspec()
	local fs = "button[5.25,5.925;4.9375,0.8;world_load;" .. core.formspec_escape("불러오기") .. "]"
	if load_world_status ~= "" then
		fs = fs .. "label[0.375,6.05;" .. core.formspec_escape(load_world_status) .. "]"
	end
	return fs
end

-- 이 탭의 버튼 핸들러 앞에서 호출한다. 처리했으면 true.
local function handle_load_world(fields)
	if fields["world_load"] then
		load_world_status = ""
		core.show_path_select_dialog(LOAD_WORLD_DIALOG, "불러올 월드 폴더 선택", false)
		return true
	end
	local accepted_path = fields[LOAD_WORLD_DIALOG .. "_accepted"]
	if accepted_path and accepted_path ~= "" then
		import_world(accepted_path)
		return true
	end
	return false
end
-- [ai_worldgen:load_world END]

