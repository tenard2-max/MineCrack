<#
.SYNOPSIS
  ContentDB 에서 받은 오픈소스 모드를 Luanti 에 설치하고, 시작 시 고를 수 있는 월드 2개를 만든다.

.DESCRIPTION
  새로 만든 코드는 없다. 이미 받아 둔 모드(third_party/extra_mods)와 게임(third_party/VoxeLibre,
  third_party/minetest_game)을 Luanti 사용자 폴더에 정션(링크)으로 연결하기만 한다.

  1) games/  : VoxeLibre, minetest_game 연결
  2) mods/   : extra_mods 안의 모든 모드와 ai_worldgen 연결 (월드 설정 화면에서 모드별로 켜고 끈다)
  3) worlds/ : 월드 2개 생성
       - Castle_VoxeLibre : VoxeLibre 와 호환되는 모드만 켬
       - Castle_MTG       : Minetest Game 의 default 가 필요한 모드를 켬
  이미 있는 월드는 덮어쓰지 않는다. (-Recreate 로 월드를 새로 만든다)
#>
param(
    [string]$LuantiRoot = "",
    [switch]$Recreate
)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$ThirdParty = Join-Path $ProjectRoot "third_party"
$ExtraMods = Join-Path $ThirdParty "extra_mods"

# --- Luanti 사용자 폴더(winget 포터블 설치 폴더) 찾기 ---
if (-not $LuantiRoot) {
    $PackageRoot = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages"
    $Exe = Get-ChildItem $PackageRoot -Directory -Filter "LuantiTeam.Luanti*" -ErrorAction SilentlyContinue |
        ForEach-Object { Get-ChildItem $_.FullName -Recurse -Filter "luanti.exe" -ErrorAction SilentlyContinue } |
        Select-Object -First 1
    if (-not $Exe) { throw "luanti.exe 를 찾지 못했습니다. -LuantiRoot 로 지정하세요." }
    $LuantiRoot = Split-Path -Parent (Split-Path -Parent $Exe.FullName)
}
Write-Host "Luanti 폴더: $LuantiRoot"

function New-Link([string]$LinkPath, [string]$Target) {
    if (Test-Path $LinkPath) { (Get-Item $LinkPath -Force).Delete() }
    New-Item -ItemType Junction -Path $LinkPath -Target $Target | Out-Null
}

function Get-ModName([string]$Dir) {
    # mod.conf 의 name 이 있으면 그것을, 없으면 폴더 이름을 모드 이름으로 쓴다.
    $Conf = Join-Path $Dir "mod.conf"
    if (Test-Path $Conf) {
        $Line = Get-Content $Conf | Where-Object { $_ -match "^\s*name\s*=" } | Select-Object -First 1
        if ($Line) { return ($Line -split "=", 2)[1].Trim() }
    }
    return Split-Path -Leaf $Dir
}

function Find-ContentRoots([string]$Dir) {
    # 가장 바깥쪽의 모드/모드팩 폴더를 찾는다. (찾으면 그 안쪽은 더 내려가지 않는다)
    $IsPack = (Test-Path (Join-Path $Dir "modpack.conf")) -or (Test-Path (Join-Path $Dir "modpack.txt"))
    $IsMod = (Test-Path (Join-Path $Dir "mod.conf")) -or (Test-Path (Join-Path $Dir "init.lua"))
    if ($IsPack -or $IsMod) { return ,@{ Path = $Dir; IsPack = $IsPack } }
    $Found = @()
    foreach ($Child in Get-ChildItem $Dir -Directory) { $Found += Find-ContentRoots $Child.FullName }
    return $Found
}

# 1) 게임 연결
New-Item -ItemType Directory -Force (Join-Path $LuantiRoot "games") | Out-Null
New-Link (Join-Path $LuantiRoot "games\VoxeLibre") (Join-Path $ThirdParty "VoxeLibre")
New-Link (Join-Path $LuantiRoot "games\minetest_game") (Join-Path $ThirdParty "minetest_game")

# 1-2) 텍스처 팩 연결 (third_party/extra_textures/<이름>) 과 기본 텍스처 팩 지정
#      메인 메뉴 > 설정 > 콘텐츠 > 텍스처 팩 선택 에서 바꿀 수 있다.
$ExtraTextures = Join-Path $ThirdParty "extra_textures"
if (Test-Path $ExtraTextures) {
    New-Item -ItemType Directory -Force (Join-Path $LuantiRoot "textures") | Out-Null
    foreach ($Pack in Get-ChildItem $ExtraTextures -Directory) {
        New-Link (Join-Path $LuantiRoot "textures\$($Pack.Name)") $Pack.FullName
        Write-Host "텍스처 팩 연결: $($Pack.Name)"
    }
    $ConfPath = Join-Path $LuantiRoot "luanti.conf"
    $DefaultPack = Join-Path $LuantiRoot "textures\polygonia"
    if ((Test-Path $DefaultPack) -and -not ((Test-Path $ConfPath) -and (Select-String -Path $ConfPath -Pattern "^\s*texture_path\s*=" -Quiet))) {
        Add-Content $ConfPath "texture_path = $DefaultPack" -Encoding ASCII
        Write-Host "기본 텍스처 팩: polygonia"
    }
}

# 1-3) 셰이더 설정 세트 (Luanti 5.18 내장 셰이더의 클라이언트 설정). 이미 있는 값도 이 값으로 덮어쓴다.
#      Luanti 가 켜져 있으면 종료 시 설정을 다시 쓰므로, 실행 중이 아닐 때 적용한다.
#      메인 메뉴 > 설정 > 그래픽과 소리 에서 개별로 바꿀 수 있다.
$ShaderSettings = [ordered]@{
    "enable_post_processing"      = "true"   # 후처리(블룸, 노출, 체적광의 전제)
    "enable_bloom"                = "true"
    "enable_volumetric_lighting"  = "true"
    "enable_auto_exposure"        = "true"
    "enable_dynamic_shadows"      = "true"
    "shadow_map_max_distance"     = "140"
    "shadow_map_texture_size"     = "2048"
    "shadow_filters"              = "1"
    "shadow_soft_radius"          = "5"
    "enable_translucent_foliage"  = "true"
    "enable_water_reflections"    = "true"
    "enable_waving_water"         = "true"
    "enable_waving_plants"        = "true"
    "enable_waving_leaves"        = "false" # 동적 그림자와 함께 쓰면 제약이 있어 끔
    "mip_map"                     = "true"  # 고해상도 텍스처의 먼 거리 깜박임 완화
    "trilinear_filter"            = "true"
    "anisotropic_filter"          = "true"
}
if (-not (Get-Process -Name luanti -ErrorAction SilentlyContinue)) {
    $ConfPath = Join-Path $LuantiRoot "luanti.conf"
    $Existing = if (Test-Path $ConfPath) { @(Get-Content $ConfPath) } else { @() }
    foreach ($Key in $ShaderSettings.Keys) {
        $Existing = @($Existing | Where-Object { $_ -notmatch "^\s*$Key\s*=" })
        $Existing += "$Key = $($ShaderSettings[$Key])"
    }
    $Existing | Set-Content $ConfPath -Encoding ASCII
    Write-Host "셰이더 설정 세트 적용 ($($ShaderSettings.Count)개)"
} else {
    Write-Warning "Luanti 가 실행 중이라 셰이더 설정을 건너뜁니다. 종료한 뒤 다시 실행하세요."
}

# 2) 모드 연결: 폴더 이름 = 모드 이름 (모드팩은 안쪽 모드 이름을 모아 둔다)
$ModsDir = Join-Path $LuantiRoot "mods"
New-Item -ItemType Directory -Force $ModsDir | Out-Null
$AllModNames = New-Object System.Collections.Generic.List[string]
foreach ($Package in Get-ChildItem $ExtraMods -Directory | Where-Object { $_.Name -ne "_zips" }) {
    foreach ($Root in Find-ContentRoots $Package.FullName) {
        $LinkName = if ($Root.IsPack) { Split-Path -Leaf $Root.Path } else { Get-ModName $Root.Path }
        # zip 최상위가 모드 자체인 경우(폴더 이름이 "작성자__모드")에는 모드 이름만 쓴다.
        if ($LinkName -eq $Package.Name) { $LinkName = ($Package.Name -split "__", 2)[1] }
        New-Link (Join-Path $ModsDir $LinkName) $Root.Path
        if ($Root.IsPack) {
            foreach ($Inner in Get-ChildItem $Root.Path -Recurse -Directory |
                Where-Object { (Test-Path (Join-Path $_.FullName "init.lua")) }) {
                $AllModNames.Add((Get-ModName $Inner.FullName))
            }
        } else {
            $AllModNames.Add($LinkName)
        }
    }
}
# 2-1) 라이선스 대체: mcl_decor 의 커튼 소리는 CC BY-NC 4.0(비상업 전용)이라
#      VoxeLibre 에 들어 있는 천 소리(mcl_sounds_cloth.1.ogg, CC BY-SA 4.0, Alecia Shepherd)로 바꾼다.
#      원본 파일(SHA256 이 일치할 때만)을 다시 받았을 때도 자동으로 바꿔 준다. (DOCS/LICENSES.md 7장, DEC-036)
$CurtainSound = Join-Path $ExtraMods "EmoryNB__mcl_decor\mcl_decor\sounds\mcl_decor_curtain.ogg"
$ClothSound = Join-Path $ThirdParty "VoxeLibre\mods\CORE\mcl_sounds\sounds\mcl_sounds_cloth.1.ogg"
$NcSoundHash = "D6306CC67367BB889D6E62AEC7DEE815702AB7741BD5CFB25B1ECCF24BFF9460"
if ((Test-Path $CurtainSound) -and (Test-Path $ClothSound)) {
    if ((Get-FileHash $CurtainSound -Algorithm SHA256).Hash -eq $NcSoundHash) {
        Copy-Item $ClothSound $CurtainSound -Force
        Write-Host "비상업(CC BY-NC) 커튼 소리를 CC BY-SA 4.0 천 소리로 교체했습니다."
    }
}

New-Link (Join-Path $ModsDir "ai_worldgen") (Join-Path $ProjectRoot "mods\ai_worldgen")
Write-Host ("연결한 모드 이름: " + (($AllModNames | Sort-Object -Unique) -join ", "))

# 3) 월드 2개: 프로필별로 켜 둘 모드 목록 (월드 설정 화면에서 바꿀 수 있다)
$SchematicMods = @("handle_schematics", "mg_villages", "basic_houses", "exploration_catholic_church")
$Profiles = @{
    "Castle_VoxeLibre" = @{
        GameId = "VoxeLibre"
        Mods = $SchematicMods + @("ai_worldgen", "towns", "living_villages", "mcl_decor")
    }
    "Castle_MTG" = @{
        GameId = "minetest"   # minetest_game 폴더의 게임 ID 는 엔진에서 "minetest" 로 취급된다
        Mods = $SchematicMods + @(
            "nativevillages", "people", "mobs", "villages_mtg", "more_structures", "ruined_structures",
            "dungeon_loot_chests", "simple_ruins", "simple_ruins_shipwrecks", "castle", "castle_farming",
            "castle_gates", "castle_lighting", "castle_masonry", "castle_shields", "castle_storage",
            "castle_tapestries", "castle_weapons", "crafting_bench", "orbs_of_time", "ropes", "anvil",
            "unifieddyes", "lootchests", "lootchests_default", "magic_materials",
            "voxelibre_shader_preset_port")   # VoxeLibre 에는 같은 프리셋이 내장돼 있어 MTG 월드에만 켠다
    }
}

$WorldsDir = Join-Path $LuantiRoot "worlds"
New-Item -ItemType Directory -Force $WorldsDir | Out-Null
foreach ($WorldName in $Profiles.Keys) {
    $World = Join-Path $WorldsDir $WorldName
    if ((Test-Path $World) -and -not $Recreate) { Write-Host "월드 유지: $WorldName"; continue }
    if (Test-Path $World) { Remove-Item $World -Recurse -Force }
    New-Item -ItemType Directory -Force $World | Out-Null
    $Profile = $Profiles[$WorldName]
    $Lines = @(
        "gameid = $($Profile.GameId)", "world_name = $WorldName", "backend = sqlite3",
        "player_backend = sqlite3", "auth_backend = sqlite3", "mod_storage_backend = sqlite3",
        "creative_mode = true", "enable_damage = false")
    foreach ($Name in ($Profile.Mods | Sort-Object -Unique)) { $Lines += "load_mod_$Name = true" }
    $Lines | Set-Content (Join-Path $World "world.mt") -Encoding ASCII
    Write-Host "월드 생성: $WorldName ($($Profile.GameId), 모드 $($Profile.Mods.Count)개)"
}
Write-Host "완료. Luanti 를 실행하면 메인 메뉴에서 월드를 고를 수 있습니다."
