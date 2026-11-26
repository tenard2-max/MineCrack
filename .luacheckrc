-- luacheck 설정: Luanti(LuaJIT, Lua 5.1 문법) 모드용
-- 실행: tools\bin\luacheck.exe .   (요건서 10장: 커밋 전 경고 0건)

std = "lua51"
max_line_length = 120

-- 외부 폴더(VoxeLibre 소스, 도구)는 검사하지 않는다.
exclude_files = {
    "third_party/**",
    "tools/bin/**",
    "testworld/**",
}

-- Luanti 가 제공하는 읽기 전용 전역
read_globals = {
    "core",
    "vector",
    "VoxelArea",
    "PcgRandom",
    "dump",
}

-- 단위 테스트는 가짜 core 전역을 직접 설치하므로 전역 쓰기를 허용한다.
files["mods/ai_worldgen/tests/**"] = {
    globals = { "core" },
    ignore = { "212" }, -- 사용하지 않는 인자(테스트용 콜백)
}

-- 개발용 셀프 테스트 모드도 core 의 필드를 교체한다.
files["tools/testmods/**"] = {
    globals = { "core" },
}
