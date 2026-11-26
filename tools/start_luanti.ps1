<#
.SYNOPSIS
  Luanti 를 실행한다. 월드 이름을 주면 그 월드로 바로 들어가고, 안 주면 메인 메뉴를 연다.

.DESCRIPTION
  새 코드가 아니라 실행 도우미다. luanti.exe 위치(winget 포터블 설치 폴더)를 자동으로 찾는다.
  월드와 모드 연결은 tools/install_open_mods.ps1 가 미리 해 둔다.
  예) start_luanti.ps1 -World Castle_VoxeLibre -GameId VoxeLibre
#>
param(
    [string]$World = "",
    [string]$GameId = "VoxeLibre"
)

$ErrorActionPreference = "Stop"

$PackageRoot = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages"
$Exe = Get-ChildItem $PackageRoot -Directory -Filter "LuantiTeam.Luanti*" -ErrorAction SilentlyContinue |
    ForEach-Object { Get-ChildItem $_.FullName -Recurse -Filter "luanti.exe" -ErrorAction SilentlyContinue } |
    Select-Object -First 1
if (-not $Exe) { throw "luanti.exe 를 찾지 못했습니다. winget install LuantiTeam.Luanti 로 설치하세요." }

$LuantiRoot = Split-Path -Parent (Split-Path -Parent $Exe.FullName)

if (Get-Process -Name luanti -ErrorAction SilentlyContinue) {
    Write-Warning "Luanti 가 이미 실행 중입니다. 창이 두 개 뜰 수 있습니다."
}

if ($World) {
    $WorldPath = Join-Path $LuantiRoot "worlds\$World"
    if (-not (Test-Path $WorldPath)) {
        throw "월드 '$World' 가 없습니다. 먼저 install_mods.bat 를 실행하세요."
    }
    Write-Host "월드로 바로 들어갑니다: $World ($GameId)"
    Start-Process $Exe.FullName -WorkingDirectory $LuantiRoot -ArgumentList @(
        "--go", "--world", "`"$WorldPath`"", "--gameid", $GameId)
} else {
    Write-Host "메인 메뉴를 엽니다."
    Start-Process $Exe.FullName -WorkingDirectory $LuantiRoot
}
