-- mc_convert_verify/init.lua
-- 마인크래프트 -> Luanti 변환기의 "개발/검증 전용" 도구이다. 게임플레이 기능은 없다.
-- 이 모드는 변환 결과 월드를 복사한 임시 폴더의 worldmods 에만 복사되어 쓰이며,
-- 사용자의 실제 월드에는 설치되지 않는다. (converter/verify/headless_verify.py 가 관리)
--
-- 동작:
--   1) 모든 모드가 로드되면 등록된 노드 목록을 <월드>/registered_nodes.tsv 로 저장한다.
--      (블록 대응표의 대상 노드가 실제로 존재하는지 확인하는 기준 자료)
--   2) <월드>/verify_expect.json 이 있으면 해당 노드들을 core.load_area 로 읽어
--      이름/param2 가 기대와 같은지 비교하고 "[CONVERT_VERIFY]" 접두어로 로그에 남긴다.
--   3) 마지막에 서버를 종료한다.
--
-- verify_expect.json 형식:
--   { "nodes": [ {"x":0,"y":0,"z":0,"name":"mcl_core:stone","param2":0}, ... ] }
--   param2 를 생략하면 param2 는 비교하지 않는다.
--   "expect_light_above_zero": [ {"x":..,"y":..,"z":..} ] 는 해당 위치의 빛이 0 보다 큰지 확인한다.
--   "world_spawn": {"x":..,"y":..,"z":..} 는 mcl_spawn.get_world_spawn_pos() 가 그 위치인지 확인한다. (ORD-030)

local worldpath = core.get_worldpath()
local TAG = "[CONVERT_VERIFY] "

local function log_line(text)
	-- print 는 stdout 으로 나가고, core.log 는 debug.txt 로 간다. 둘 다 남겨 둔다.
	print(TAG .. text)
	core.log("action", TAG .. text)
end

local function write_file(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
end

local function read_file(path)
	local handle = io.open(path, "rb")
	if not handle then
		return nil
	end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- 등록된 노드 목록을 탭 구분 텍스트로 저장한다.
local function dump_registered_nodes()
	local names = {}
	for name in pairs(core.registered_nodes) do
		names[#names + 1] = name
	end
	table.sort(names)
	local lines = {}
	for _, name in ipairs(names) do
		local definition = core.registered_nodes[name]
		-- 열: 이름, paramtype2, drawtype, paramtype, sunlight_propagates(0/1), light_source(0~14)
		-- 뒤의 세 열은 변환기가 조명(param1)을 직접 계산하는 데 쓴다. (converter/lighting.py)
		lines[#lines + 1] = table.concat({
			name,
			definition.paramtype2 or "none",
			definition.drawtype or "normal",
			definition.paramtype or "none",
			definition.sunlight_propagates and "1" or "0",
			tostring(definition.light_source or 0),
		}, "\t")
	end
	write_file(worldpath .. "/registered_nodes.tsv", table.concat(lines, "\n") .. "\n")
	log_line("registered_nodes.tsv 저장: " .. #names .. "개")
end

--- 기대값 파일을 읽어 노드를 비교한다. 반환: 실패 개수
local function verify_nodes(expect)
	-- 비교 대상 영역을 한 번에 로드한다. 디스크에 있는 블록만 읽고 새로 생성하지는 않는다.
	local min_pos, max_pos
	for _, item in ipairs(expect.nodes or {}) do
		if not min_pos then
			min_pos = { x = item.x, y = item.y, z = item.z }
			max_pos = { x = item.x, y = item.y, z = item.z }
		else
			min_pos = { x = math.min(min_pos.x, item.x), y = math.min(min_pos.y, item.y), z = math.min(min_pos.z, item.z) }
			max_pos = { x = math.max(max_pos.x, item.x), y = math.max(max_pos.y, item.y), z = math.max(max_pos.z, item.z) }
		end
	end
	if min_pos then
		core.load_area(min_pos, max_pos)
	end

	local ok_count, fail_count = 0, 0
	for _, item in ipairs(expect.nodes or {}) do
		local pos = { x = item.x, y = item.y, z = item.z }
		local node = core.get_node(pos)
		local problems = {}
		if node.name ~= item.name then
			problems[#problems + 1] = ("이름 %s != 기대 %s"):format(node.name, item.name)
		end
		if item.param2 ~= nil and node.param2 ~= item.param2 then
			problems[#problems + 1] = ("param2 %d != 기대 %d"):format(node.param2, item.param2)
		end
		if not core.registered_nodes[node.name] then
			problems[#problems + 1] = "등록되지 않은 노드(unknown)"
		end
		if #problems == 0 then
			ok_count = ok_count + 1
		else
			fail_count = fail_count + 1
			log_line(("FAIL (%d,%d,%d): %s"):format(pos.x, pos.y, pos.z, table.concat(problems, ", ")))
		end
	end

	for _, item in ipairs(expect.expect_light_above_zero or {}) do
		local pos = { x = item.x, y = item.y, z = item.z }
		-- 낮 12시로 가정해 시간 의존성을 없앤다. (0.5 = 정오)
		local light = core.get_node_light(pos, 0.5)
		log_line(("LIGHT (%d,%d,%d) = %s"):format(pos.x, pos.y, pos.z, tostring(light)))
		if not light or light <= 0 then
			fail_count = fail_count + 1
			log_line(("FAIL (%d,%d,%d): 빛이 0 이하"):format(pos.x, pos.y, pos.z))
		else
			ok_count = ok_count + 1
		end
	end

	-- "expect_light": [ {"x":..,"y":..,"z":..,"min":0,"max":15,"time":0.5} ]
	-- 해당 위치의 빛이 [min, max] 범위인지 확인한다. time 은 하루 중 시각(0~1, 0.5=정오, 0=자정)이며 기본 0.5.
	for _, item in ipairs(expect.expect_light or {}) do
		local pos = { x = item.x, y = item.y, z = item.z }
		local light = core.get_node_light(pos, item.time or 0.5)
		local min_light, max_light = item.min or 0, item.max or 15
		if light and light >= min_light and light <= max_light then
			ok_count = ok_count + 1
		else
			fail_count = fail_count + 1
			log_line(("FAIL (%d,%d,%d): 빛 %s 가 [%d, %d] 범위 밖 (time=%s)"):format(
				pos.x, pos.y, pos.z, tostring(light), min_light, max_light, tostring(item.time or 0.5)))
		end
	end
	-- "world_spawn": {"x":..,"y":..,"z":..}  VoxeLibre 가 읽는 월드 스폰(mcl_spawn)이 기대 위치인지 확인한다.
	-- 변환기가 mod_storage.sqlite 에 기록한 시작 위치가 실제로 게임에 전달되는지 보는 용도이다.
	if expect.world_spawn then
		local wanted = expect.world_spawn
		local actual = rawget(_G, "mcl_spawn") and mcl_spawn.get_world_spawn_pos() or nil
		if actual and actual.x == wanted.x and actual.y == wanted.y and actual.z == wanted.z then
			ok_count = ok_count + 1
		else
			fail_count = fail_count + 1
			log_line(("FAIL 월드 스폰 %s != 기대 (%d,%d,%d)"):format(
				actual and core.pos_to_string(actual) or "(mcl_spawn 없음)", wanted.x, wanted.y, wanted.z))
		end
	end

	return ok_count, fail_count
end

core.register_on_mods_loaded(function()
	dump_registered_nodes()

	-- 서버 루프가 시작된 뒤에 실행해야 core.load_area 와 종료 요청이 안전하다.
	core.after(2, function()
		local expect_text = read_file(worldpath .. "/verify_expect.json")
		if expect_text then
			local expect = core.parse_json(expect_text)
			if not expect then
				log_line("FAIL verify_expect.json 파싱 실패")
				log_line("DONE ok=0 fail=1")
			else
				-- 선택 옵션: "light_area" 가 있으면 노드 비교 전에 조명 재계산(core.fix_light)을 호출하고,
				-- "delay_seconds" 가 있으면 그만큼 더 기다린 뒤 비교한다. (엔진이 스스로 조명을 계산하는지 관찰하는 용도)
				local function run_checks()
					local ok_count, fail_count = verify_nodes(expect)
					log_line(("DONE ok=%d fail=%d"):format(ok_count, fail_count))
					core.request_shutdown("convert verify finished", false, 0)
				end
				if expect.light_area then
					local area = expect.light_area
					core.load_area(area.min, area.max)
					local fixed = core.fix_light(area.min, area.max)
					log_line("fix_light 호출 결과: " .. tostring(fixed))
				end
				core.after(expect.delay_seconds or 0, run_checks)
				return
			end
		else
			log_line("DONE (덤프만 수행)")
		end
		core.request_shutdown("convert verify finished", false, 0)
	end)
end)
