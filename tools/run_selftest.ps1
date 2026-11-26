<#
.SYNOPSIS
  Luanti 헤드리스 서버로 ai_worldgen 통합 셀프 테스트를 실행한다.

.DESCRIPTION
  1) testworld 폴더에 VoxeLibre 월드를 만들고 worldmods 에 ai_worldgen 과 셀프 테스트 모드를 연결한다.
  2) luanti --server 로 서버를 띄운다. 셀프 테스트 모드가 명령어를 실행하고 서버를 종료한다.
  3) 로그의 [SELFTEST] 줄과 ai_worldgen 관련 WARNING/ERROR 를 출력한다. 실패가 있으면 종료 코드 1.

  -FlatMode: castle_ground_adjust=false 로 서버를 띄워 M3 평지 모드를 검증한다. (기본은 지면 보정 켜짐)

  사전 준비: third_party/VoxeLibre (git clone https://github.com/VoxeLibre/VoxeLibre) 와 Luanti 설치.
#>
param(
    [string]$LuantiExe = "",
    [int]$TimeoutSeconds = 420,
    [switch]$FlatMode
)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $PSScriptRoot

# --- Luanti 실행 파일 찾기 (winget 포터블 설치 위치) ---
if (-not $LuantiExe) {
    $PackageRoot = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages"
    $Candidate = Get-ChildItem $PackageRoot -Directory -Filter "LuantiTeam.Luanti*" -ErrorAction SilentlyContinue |
        ForEach-Object { Get-ChildItem $_.FullName -Recurse -Filter "luanti.exe" -ErrorAction SilentlyContinue } |
        Select-Object -First 1
    if (-not $Candidate) { throw "luanti.exe 를 찾지 못했습니다. -LuantiExe 로 경로를 지정하세요." }
    $LuantiExe = $Candidate.FullName
}

$GameRoot = Join-Path $ProjectRoot "third_party"
if (-not (Test-Path (Join-Path $GameRoot "VoxeLibre\game.conf"))) {
    throw "third_party\VoxeLibre 가 없습니다. git clone --depth 1 https://github.com/VoxeLibre/VoxeLibre third_party/VoxeLibre"
}

# --- 테스트 월드 준비 (매번 새로 만든다: 같은 시드 -> 재현 가능) ---
$World = Join-Path $ProjectRoot "testworld"
if (Test-Path $World) { Remove-Item $World -Recurse -Force }
New-Item -ItemType Directory -Force (Join-Path $World "worldmods") | Out-Null

New-Item -ItemType Junction -Path (Join-Path $World "worldmods\ai_worldgen") `
    -Target (Join-Path $ProjectRoot "mods\ai_worldgen") | Out-Null
New-Item -ItemType Junction -Path (Join-Path $World "worldmods\ai_worldgen_selftest") `
    -Target (Join-Path $ProjectRoot "tools\testmods\ai_worldgen_selftest") | Out-Null

@"
gameid = VoxeLibre
world_name = testworld
backend = sqlite3
player_backend = sqlite3
auth_backend = sqlite3
mod_storage_backend = sqlite3
"@ | Set-Content (Join-Path $World "world.mt") -Encoding ASCII

$ConfigPath = Join-Path $World "test.conf"
@"
port = 30199
server_announce = false
mg_name = v7
fixed_map_seed = 20260101
max_forceloaded_blocks = 200
"@ | Set-Content $ConfigPath -Encoding ASCII

if ($FlatMode) {
    # M3 평지 모드(castle_ground_adjust=false) 검증: 지면 보정 시나리오 대신 평지 가정 동작을 확인한다.
    Add-Content $ConfigPath "ai_worldgen.castle_ground_adjust = false" -Encoding ASCII
}

$LogPath = Join-Path $World "debug.txt"

# --- 서버 실행 ---
$env:MINETEST_GAME_PATH = $GameRoot
$env:LUANTI_GAME_PATH = $GameRoot
Write-Host "Luanti: $LuantiExe"
$Process = Start-Process -FilePath $LuantiExe -PassThru -NoNewWindow `
    -ArgumentList @("--server", "--world", "`"$World`"", "--gameid", "VoxeLibre",
        "--config", "`"$ConfigPath`"", "--logfile", "`"$LogPath`"") `
    -RedirectStandardOutput (Join-Path $World "stdout.log") `
    -RedirectStandardError (Join-Path $World "stderr.log")

if (-not $Process.WaitForExit($TimeoutSeconds * 1000)) {
    Write-Warning "제한 시간($TimeoutSeconds 초) 초과: 서버를 강제 종료합니다."
    Stop-Process -Id $Process.Id -Force
}

# --- 결과 출력 ---
$Lines = @()
foreach ($File in @($LogPath, (Join-Path $World "stdout.log"), (Join-Path $World "stderr.log"))) {
    if (Test-Path $File) { $Lines += Get-Content $File -Encoding UTF8 }
}
Write-Host "---- [SELFTEST] ----"
$Lines | Where-Object { $_ -match "SELFTEST" } | Select-Object -Unique | ForEach-Object { Write-Host $_ }
Write-Host "---- ai_worldgen / 오류 / 경고 (ai_worldgen 관련 + ERROR) ----"
$Lines | Where-Object { $_ -match "ai_worldgen" -and $_ -notmatch "SELFTEST" -or $_ -match "ERROR\[" } |
    Select-Object -Unique | Select-Object -First 60 | ForEach-Object { Write-Host $_ }

$Failed = $Lines | Where-Object { $_ -match "\[SELFTEST\] FAIL" }
$Done = $Lines | Where-Object { $_ -match "\[SELFTEST\] DONE" }
if (-not $Done) { Write-Host "셀프 테스트가 끝까지 실행되지 않았습니다."; exit 1 }
if ($Failed) { exit 1 }
exit 0
