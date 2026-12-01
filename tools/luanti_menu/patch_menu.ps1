<#
  Luanti 메인 메뉴(builtin/mainmenu/tab_local.lua)에 "불러오기" 버튼을 추가하는 패치 스크립트.
  - 멱등: 이미 적용되어 있으면 아무것도 하지 않는다. (-Force 로 재적용)
  - 원본은 tab_local.lua.orig 로 한 번만 백업한다. -Revert 로 원상 복구한다.
  - Luanti 를 업데이트하면 tab_local.lua 가 덮어써지므로 이 스크립트를 다시 실행한다.
  사용: patch_menu.ps1 [-Revert] [-Force]
#>
param(
    [switch]$Revert,
    [switch]$Force
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$BeginMarker = "-- [ai_worldgen:load_world BEGIN]"
$EndMarker = "-- [ai_worldgen:load_world END]"
$FormspecHook = "`tretval = retval .. load_world_formspec() -- [ai_worldgen:load_world]"
$HandlerHook = "`tif handle_load_world(this, fields) then return true end -- [ai_worldgen:load_world]"

# 삽입 위치(앵커). 원본 파일의 해당 줄 바로 앞에 끼워 넣는다.
$AnchorHelpers = "local function get_formspec(tabview, name, tabdata)"
$AnchorFormspec = "`treturn retval`nend`n`nlocal function main_button_handler"
$AnchorHandler = "`tif fields[`"world_create`"] ~= nil then"

function Find-LuantiRoot {
    $packageRoot = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages"
    $exe = Get-ChildItem $packageRoot -Directory -Filter "LuantiTeam.Luanti*" -ErrorAction SilentlyContinue |
        ForEach-Object { Get-ChildItem $_.FullName -Recurse -Filter "luanti.exe" -ErrorAction SilentlyContinue } |
        Select-Object -First 1
    if (-not $exe) { throw "luanti.exe 를 찾지 못했습니다. winget install LuantiTeam.Luanti 로 설치하세요." }
    return Split-Path -Parent (Split-Path -Parent $exe.FullName)
}

function Insert-Before([string]$Text, [string]$Anchor, [string]$Addition) {
    $index = $Text.IndexOf($Anchor)
    if ($index -lt 0) { throw "앵커를 찾지 못했습니다(Luanti 버전이 달라졌을 수 있음): $($Anchor.Trim())" }
    if ($Text.IndexOf($Anchor, $index + 1) -ge 0) { throw "앵커가 두 곳 이상입니다: $($Anchor.Trim())" }
    return $Text.Insert($index, $Addition)
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$luantiRoot = Find-LuantiRoot
$tabFile = Join-Path $luantiRoot "builtin\mainmenu\tab_local.lua"
$backupFile = "$tabFile.orig"

if ($Revert) {
    if (-not (Test-Path $backupFile)) { Write-Host "백업(.orig)이 없어 되돌릴 것이 없습니다."; return }
    Copy-Item $backupFile $tabFile -Force
    Write-Host "원상 복구했습니다: $tabFile"
    return
}

if (Get-Process -Name luanti -ErrorAction SilentlyContinue) {
    Write-Warning "Luanti 가 실행 중입니다. 패치는 다음 실행부터 반영됩니다."
}

if ((Test-Path $backupFile) -and -not $Force) {
    $current = [IO.File]::ReadAllText($tabFile, [System.Text.Encoding]::UTF8)
    if ($current.Contains($BeginMarker)) { Write-Host "이미 적용되어 있습니다."; return }
}

# 항상 깨끗한 원본에서 시작한다. (.orig 가 있으면 그것, 없으면 지금 파일을 백업)
if (-not (Test-Path $backupFile)) {
    $first = [IO.File]::ReadAllText($tabFile, [System.Text.Encoding]::UTF8)
    if ($first.Contains($BeginMarker)) { throw "이미 패치된 파일인데 .orig 백업이 없습니다. Luanti 를 재설치하세요." }
    Copy-Item $tabFile $backupFile
}
$original = [IO.File]::ReadAllText($backupFile, [System.Text.Encoding]::UTF8)
$usesCrlf = $original.Contains("`r`n")
$text = $original.Replace("`r`n", "`n")

$helperBlock = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "load_world.lua"), [System.Text.Encoding]::UTF8).Replace("`r`n", "`n")

$text = Insert-Before $text $AnchorHelpers $helperBlock
$text = Insert-Before $text $AnchorFormspec ($FormspecHook + "`n")
$text = Insert-Before $text $AnchorHandler ($HandlerHook + "`n")

if ($usesCrlf) { $text = $text.Replace("`n", "`r`n") }
[IO.File]::WriteAllText($tabFile, $text, $utf8NoBom)
Write-Host "적용 완료: $tabFile"
Write-Host "되돌리려면: patch_menu.ps1 -Revert"
