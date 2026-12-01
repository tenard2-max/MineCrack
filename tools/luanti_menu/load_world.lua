-- [ai_worldgen:load_world BEGIN]
-- Luanti 메인 메뉴 "게임 시작" 탭의 "불러오기" 기능.
-- 월드 폴더(변환기가 만든 폴더 등)를 골라 worlds 폴더로 복사하고 목록에 바로 반영한다.
-- 엔진 기본 폴더 선택창은 루트에서 다른 드라이브로 이동할 수 없어서, 드라이브 버튼이 있는
-- 폴더 탐색 대화상자를 직접 만들어 쓴다.
-- 이 블록은 tools/luanti_menu/patch_menu.ps1 이 tab_local.lua 에 삽입한다. 직접 편집하지 말고
-- 이 파일을 고친 뒤 patch_menu.ps1 을 다시 실행한다.

-- 불러오기 결과 안내문 (탭 왼쪽 아래와 탐색 대화상자에 표시). 빈 문자열이면 표시하지 않는다.
local load_world_status = ""
-- 탐색 대화상자를 다시 열 때 마지막 위치에서 시작한다.
local load_world_last_dir = nil
-- 폴더가 너무 많으면(예: C:/Windows) 목록 표시 속도를 위해 "[월드]" 표시 검사를 생략한다.
local MAX_DIRS_FOR_WORLD_MARKER = 150

--------------------------------------------------------------------------------
-- 경로 도우미
--------------------------------------------------------------------------------

local function normalize_path(path)
	-- 구분자를 "/" 로 통일하고 끝의 구분자를 제거한다. 비교용이다.
	return (path:gsub("\\", "/"):gsub("/+$", ""))
end

-- 디렉터리 경로의 표준형. 드라이브 루트는 "D:/", 유닉스 루트는 "/" 로 둔다.
local function canonical_dir(path)
	local normalized = normalize_path(path)
	if normalized == "" then
		return "/"
	end
	if normalized:match("^%a:$") then
		return normalized .. "/"
	end
	return normalized
end

local function join_path(dir, name)
	if dir:sub(-1) == "/" then
		return dir .. name
	end
	return dir .. "/" .. name
end

-- 한 단계 위 폴더. 루트에서는 자기 자신을 돌려준다.
local function parent_dir(dir)
	local normalized = normalize_path(dir)
	local parent = normalized:match("^(.*)/[^/]+$")
	if parent == nil then
		return canonical_dir(normalized)
	end
	return canonical_dir(parent)
end

local function path_basename(path)
	local name = normalize_path(path):match("[^/]+$") or ""
	if name:match("^%a:$") then
		return "" -- 드라이브 루트 ("D:")
	end
	return name
end

-- 메뉴 API 는 읽을 수 없는 경로(비어 있는 카드리더 드라이브 등)에서 예외를 던진다.
-- 탐색 중 오류로 메뉴 전체가 멈추지 않도록 항상 안전 래퍼를 통해 호출한다.
local function is_dir_safe(path)
	local ok, result = pcall(core.is_dir, path)
	return ok and result == true
end

local function get_dir_list_safe(path, want_dirs)
	local ok, result = pcall(core.get_dir_list, path, want_dirs)
	if ok and type(result) == "table" then
		return result
	end
	return {}
end
local function dir_has_entry(dir, entry_name, want_dirs)
	for _, name in ipairs(get_dir_list_safe(dir, want_dirs)) do
		if name == entry_name then
			return true
		end
	end
	return false
end

-- 접근 가능한 드라이브 문자 목록(Windows). 다른 OS 에서는 빈 목록이다. A:, B: 는 건너뛴다.
local function list_drive_letters()
	local letters = {}
	for code = string.byte("C"), string.byte("Z") do
		local letter = string.char(code)
		if is_dir_safe(letter .. ":/") then
			table.insert(letters, letter)
		end
	end
	return letters
end

local function list_subdirs(dir)
	local names = {}
	for _, name in ipairs(get_dir_list_safe(dir, true)) do
		if name ~= "." and name ~= ".." then
			table.insert(names, name)
		end
	end
	table.sort(names, function(a, b) return a:lower() < b:lower() end)
	return names
end

--------------------------------------------------------------------------------
-- 월드 가져오기
--------------------------------------------------------------------------------

local function find_free_world_name(worlds_dir, base_name)
	local candidate = base_name
	local suffix = 2
	while is_dir_safe(worlds_dir .. DIR_DELIM .. candidate) do
		candidate = base_name .. "_" .. suffix
		suffix = suffix + 1
	end
	return candidate
end

local function read_world_gameid(world_dir)
	local world_settings = Settings(world_dir .. DIR_DELIM .. "world.mt")
	return world_settings and world_settings:get("gameid") or nil
end

-- path 가 dir 바로 아래(또는 더 깊은 곳)에 있는지 본다. 대소문자는 무시한다.
local function is_inside_dir(path, dir)
	local prefix = normalize_path(dir):lower() .. "/"
	return normalize_path(path):lower():sub(1, #prefix) == prefix
end

-- 선택한 폴더를 검사해 문제가 있으면 안내문(문자열)을, 정상이면 nil 을 돌려준다.
local function validate_world_source(source_dir)
	if not is_dir_safe(source_dir) then
		return "폴더를 찾을 수 없습니다."
	end
	if dir_has_entry(source_dir, "world.mt", false) then
		if path_basename(source_dir) == "" then
			return "드라이브 루트는 불러올 수 없습니다."
		end
		return nil
	end
	if dir_has_entry(source_dir, "level.dat", false) or dir_has_entry(source_dir, "region", true) then
		return "마인크래프트 세이브입니다. 먼저 변환기(converter_start.bat)로 변환하세요."
	end
	return "Luanti 월드 폴더가 아닙니다. (world.mt 없음)"
end

-- 메뉴 월드 목록에서 world_dir 과 같은 경로의 월드를 찾아 선택하고, 그 월드의 게임 탭으로 전환한다.
-- 경로로 비교하므로 world.mt 의 world_name 과 폴더 이름이 달라도 정확히 맞는다.
-- 찾으면 (월드 이름, 게임 설치 여부, gameid) 를, 못 찾으면 nil 을 돌려준다.
local function select_world_in_menu(world_dir)
	menudata.worldlist:refresh()
	local wanted_path = normalize_path(world_dir):lower()
	for raw_index, world in ipairs(menudata.worldlist:get_raw_list()) do
		if world.path and normalize_path(world.path):lower() == wanted_path then
			core.settings:set("mainmenu_last_selected_world", raw_index)
			local game = world.gameid and pkgmgr.find_by_gameid(world.gameid)
			if game then
				apply_game(game)
			end
			return world.name, game ~= nil, world.gameid
		end
	end
	return nil
end

-- worlds 폴더 안에 이미 있는 월드(변환기가 바로 만든 월드 등)는 복사하지 않고 목록에서 선택만 한다.
-- 성공하면 true, 실패하면 false (이유는 load_world_status).
local function open_existing_world(world_dir)
	if not dir_has_entry(world_dir, "world.mt", false) then
		load_world_status = "Luanti 월드 폴더가 아닙니다. (world.mt 없음)"
		return false
	end
	local world_name, game_installed, gameid = select_world_in_menu(world_dir)
	if world_name == nil then
		load_world_status = "월드 목록에서 찾지 못했습니다. 게임 아이콘 탭을 확인하세요."
		return false
	end
	if game_installed then
		load_world_status = "선택함: " .. world_name
	else
		load_world_status = "'" .. world_name .. "' 의 게임 '" .. tostring(gameid) .. "' 이(가) 설치되어 있지 않습니다."
	end
	return true
end

-- 선택한 폴더를 worlds 로 복사해 불러온다. 성공하면 true, 실패하면 false (이유는 load_world_status).
local function import_world(source_dir)
	local worlds_dir = core.get_user_path() .. DIR_DELIM .. "worlds"
	if is_inside_dir(source_dir, worlds_dir) then
		return open_existing_world(source_dir)
	end

	local problem = validate_world_source(source_dir)
	if problem then
		load_world_status = problem
		return false
	end

	local target_name = find_free_world_name(worlds_dir, path_basename(source_dir))
	local target_dir = worlds_dir .. DIR_DELIM .. target_name
	-- keep_source=true: 원본은 지우지 않는다.
	local copy_ok, copy_result = pcall(core.copy_dir, source_dir, target_dir, true)
	if not copy_ok or not copy_result then
		pcall(core.delete_dir, target_dir)
		load_world_status = "복사에 실패했습니다. 디스크 공간과 권한을 확인하세요."
		return false
	end

	return open_existing_world(target_dir)
end

--------------------------------------------------------------------------------
-- 폴더 탐색 대화상자 (드라이브 버튼 + 폴더 목록)
--------------------------------------------------------------------------------

local function browser_target_dir(data)
	if data.selected > 0 and data.entries[data.selected] then
		return join_path(data.current_dir, data.entries[data.selected])
	end
	return data.current_dir
end

local function browser_go_to(data, dir)
	data.current_dir = canonical_dir(dir)
	data.entries = list_subdirs(data.current_dir)
	data.selected = 0
	load_world_last_dir = data.current_dir
	load_world_status = ""
end

local function shorten_for_label(text, max_chars)
	if #text <= max_chars then
		return text
	end
	return "..." .. text:sub(-(max_chars - 3))
end

local function browser_formspec(data)
	local fs = { "size[12,9,true]" }
	table.insert(fs, "label[0.3,0.2;" .. core.formspec_escape("현재 위치: " ..
		shorten_for_label(data.current_dir, 80)) .. "]")

	-- 드라이브 버튼 (현재 드라이브는 강조)
	local current_letter = data.current_dir:match("^(%a):")
	for i, letter in ipairs(data.drives) do
		local button_id = "drive_" .. letter
		local x = 0.3 + (i - 1) * 1.05
		if current_letter and current_letter:upper() == letter then
			table.insert(fs, "style[" .. button_id .. ";bgcolor=#5a8a3a]")
		end
		table.insert(fs, "button[" .. x .. ",0.7;1,0.7;" .. button_id .. ";" .. letter .. ":]")
	end

	-- 폴더 목록. 항목마다 색상 접두어를 붙여 '#' 로 시작하는 이름도 안전하게 표시한다.
	local check_world_marker = #data.entries <= MAX_DIRS_FOR_WORLD_MARKER
	local items = {}
	for _, name in ipairs(data.entries) do
		local is_world = check_world_marker and
			dir_has_entry(join_path(data.current_dir, name), "world.mt", false)
		if is_world then
			table.insert(items, "#88ff88" .. core.formspec_escape("[월드] " .. name))
		else
			table.insert(items, "#ffffff" .. core.formspec_escape(name))
		end
	end
	table.insert(fs, "textlist[0.3,1.6;11.4,5.4;dir_list;" .. table.concat(items, ",") ..
		";" .. data.selected .. ";false]")

	table.insert(fs, "label[0.3,7.3;" .. core.formspec_escape("선택: " ..
		shorten_for_label(browser_target_dir(data), 80)) .. "]")
	if load_world_status ~= "" then
		table.insert(fs, "label[0.3,7.75;" .. core.formspec_escape(load_world_status) .. "]")
	end

	table.insert(fs, "button[0.3,8.2;2.6,0.7;dir_open;" .. core.formspec_escape("열기") .. "]")
	table.insert(fs, "button[3.0,8.2;2.6,0.7;dir_up;" .. core.formspec_escape("상위 폴더") .. "]")
	table.insert(fs, "button[6.2,8.2;3.0,0.7;dir_import;" .. core.formspec_escape("이 폴더 불러오기") .. "]")
	table.insert(fs, "button[9.3,8.2;2.4,0.7;dir_cancel;" .. core.formspec_escape("취소") .. "]")
	return table.concat(fs)
end

local function browser_button_handler(this, fields)
	local data = this.data

	if fields.dir_cancel then
		load_world_status = ""
		this:delete()
		return true
	end

	for _, letter in ipairs(data.drives) do
		if fields["drive_" .. letter] then
			browser_go_to(data, letter .. ":/")
			return true
		end
	end

	if fields.dir_list then
		local event = core.explode_textlist_event(fields.dir_list)
		if event.type == "CHG" then
			data.selected = event.index
			load_world_status = ""
			return true
		elseif event.type == "DCL" and data.entries[event.index] then
			browser_go_to(data, join_path(data.current_dir, data.entries[event.index]))
			return true
		end
	end

	if fields.dir_open then
		if data.selected > 0 and data.entries[data.selected] then
			browser_go_to(data, join_path(data.current_dir, data.entries[data.selected]))
		end
		return true
	end

	if fields.dir_up then
		browser_go_to(data, parent_dir(data.current_dir))
		return true
	end

	if fields.dir_import then
		if import_world(browser_target_dir(data)) then
			this:delete()
		end
		return true
	end

	return false
end

local function create_load_world_browser()
	local browser = dialog_create("ai_load_world_browser", browser_formspec, browser_button_handler, nil)
	browser.data.drives = list_drive_letters()
	browser.data.current_dir = nil
	browser.data.entries = {}
	browser.data.selected = 0

	local start_dir = load_world_last_dir or core.get_user_path()
	if not is_dir_safe(start_dir) then
		start_dir = (browser.data.drives[1] and (browser.data.drives[1] .. ":/")) or "/"
	end
	browser_go_to(browser.data, start_dir)
	return browser
end

--------------------------------------------------------------------------------
-- 탭에 끼워 넣는 부분
--------------------------------------------------------------------------------

local function load_world_formspec()
	local fs = "button[5.25,5.925;4.9375,0.8;world_load;" .. core.formspec_escape("불러오기") .. "]"
	if load_world_status ~= "" then
		fs = fs .. "label[0.375,6.05;" .. core.formspec_escape(load_world_status) .. "]"
	end
	return fs
end

-- 이 탭의 버튼 핸들러 앞에서 호출한다. 처리했으면 true.
local function handle_load_world(this, fields)
	if fields["world_load"] then
		local browser = create_load_world_browser()
		browser:set_parent(this)
		this:hide()
		browser:show()
		return true
	end
	return false
end
-- [ai_worldgen:load_world END]

