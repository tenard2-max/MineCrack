# 사용 중인 오픈소스, 모드, 텍스처, 셰이더의 라이선스 조사

- 작성일: 2026-11-26 (ORD-022)
- 대상: 이 프로젝트가 현재 설치해 쓰는 모든 외부 자원과 우리가 직접 만든 코드
- 이 문서는 법률 자문이 아닙니다. 상업 배포나 서비스 전에는 각 저장소의 최신 `LICENSE`를 다시 확인하세요.

## 1. 결론 먼저

| 구분 | 결론 |
|---|---|
| **개인적 용도** (내 PC에서 개발, 플레이, 연구. 외부에 파일을 주지 않음) | 전부 사용 가능합니다. 출처 표기, 소스 공개 같은 의무는 "배포"할 때 생기므로 개인 사용에서는 사실상 없습니다. |
| **상업적 용도** (판매, 유료 서버, 광고 수익 서버, 유료 서비스, 유료 모드/월드 배포) | **대부분 가능하지만 조건이 붙습니다.** 출처 표기, 같은 조건으로 공개(GPL, CC BY-SA), 소스 제공을 지켜야 합니다. **예외가 하나 있습니다.** `mcl_decor` 모드에 들어 있는 커튼 소리 파일 1개가 **CC BY-NC 4.0(비상업 전용)** 이라 상업 이용이 안 됩니다. |

### 상업 이용 전에 해결해야 할 것 (우선순위 순)
1. **`mcl_decor`의 `sounds/mcl_decor_curtain.ogg`** : CC BY-NC 4.0. 상업 서비스에서는 이 모드를 빼거나 이 소리 파일을 지우고 다른 소리로 바꿔야 합니다. 현재 `Castle_VoxeLibre` 월드에서 켜져 있습니다.
2. **라이선스 파일이 없거나 표기가 서로 다른 모드**: `mg_villages`(배포 파일에 `LICENSE` 없음), `basic_houses`(`README`에 라이선스 없음), `exploration_catholic_church`(ContentDB는 CC-BY-4.0, 저장소 `LICENSE`는 MIT), `unifieddyes`(ContentDB는 GPL-2.0, 저장소 `LICENSE`는 LGPL-2 계열로 보임). 상업 사용 전에 작성자 저장소에서 직접 확인하세요.
3. **서버로 운영하면 "미디어 배포"가 됩니다.** 접속한 플레이어의 PC로 텍스처와 소리가 내려가므로, 이때는 파일 단위의 라이선스(CC BY, CC BY-SA)와 출처 표기를 지켜야 합니다.
4. **AGPL 모드**: `simple_ruins`(AGPL-3.0)를 서버에 올려 수정해서 운영하면 접속한 사용자에게 소스를 제공해야 합니다.
5. **"마인크래프트와 똑같아 보인다"는 별개 문제입니다.** VoxeLibre 코드와 미디어는 자유 라이선스지만, 상업 배포에서 이름, 로고, 화면 구성이 마인크래프트와 혼동되지 않도록 주의해야 합니다. 이 문서의 라이선스 조사 범위 밖이므로 필요하면 따로 검토하세요.

### 용어
- **개인적 용도**: 본인 PC에서만 실행하고 파일이나 서버를 외부에 공개하지 않는 경우.
- **상업적 용도**: 돈을 받거나 수익과 연결되는 배포, 서버 운영, 서비스.
- **Copyleft**: GPL, AGPL, CC BY-SA처럼 결과물도 같은 조건으로 공개하라는 조건.
- 표시: ✅ 가능, ⚠ 조건부 또는 확인 필요, ❌ 불가

## 2. 엔진, 게임, 기반 소프트웨어

| 자원 | 라이선스 | 근거 | 개인 | 상업 | 상업 시 조건 |
|---|---|---|---|---|---|
| **Luanti 5.18** (엔진, 셰이더 코드 포함) | LGPL-2.1 이상 | 설치 폴더 `doc/README.md` 배지와 표기 | ✅ | ✅ | 엔진을 고쳐서 배포하면 그 부분 소스 공개. 모드와 게임은 별개로 둘 수 있음. |
| Luanti 번들 글꼴 (Arimo, Cousine, DroidSansFallback) | 폰트별 라이선스 파일이 동봉됨 (`fonts/*-LICENSE.txt`) | 파일명으로 확인, **내용은 열어 보지 않음** | ✅ | ⚠ | 재배포 시 동봉된 라이선스 파일 유지 |
| **VoxeLibre 0.93** 코드 | GPL-3.0 이상 | `LEGAL.md`, `LICENSE.txt` | ✅ | ✅ | 배포하면 소스 공개와 GPLv3 유지. 모드마다 다른 라이선스가 있으면 둘 중 고를 수 있음(이중 라이선스) |
| VoxeLibre 텍스처, 소리 (기본값) | CC BY-SA 3.0 | `LEGAL.md` | ✅ | ✅ | 출처 표기 + 같은 조건(BY-SA) |
| VoxeLibre 텍스처의 원본 (Pixel Perfection, XSSheep) 일부 | CC BY-SA 4.0 | `LEGAL.md` | ✅ | ✅ | 출처 표기 + 같은 조건 |
| VoxeLibre 갑옷 장식 모델 (Aeonix_Aeon) | CC BY 4.0 | `LEGAL.md` | ✅ | ✅ | 출처 표기 |
| VoxeLibre 메인 메뉴 이미지 | CC0 | `LEGAL.md` | ✅ | ✅ | 없음 |
| VoxeLibre 음악 (Dark Reaven Music 등) | CC BY-SA 3.0 | `CREDITS.md` | ✅ | ✅ | 출처 표기 + 같은 조건 (Jordach의 주크박스 음악은 라이선스를 이번에 확인하지 못함) |
| VoxeLibre `mcl_hamburger` 아이콘 (Fugue) | CC BY 3.0 (아이콘 세트) | 해당 `readme.txt` | ✅ | ✅ | 출처 표기 |
| VoxeLibre 안의 기타 모드 (예: `vl_env_sounds` MIT) | 모드별로 다름 | 각 모드 `README`, `license.txt` | ✅ | ✅ | 모드별 확인 |
| **Minetest Game** 코드 | LGPL-2.1 이상 | `LICENSE.txt` | ✅ | ✅ | 수정본 배포 시 소스 공개 |
| Minetest Game 텍스처, 소리 | CC BY-SA 3.0 (일부 모드는 `README.txt`에 별도) | `LICENSE.txt` | ✅ | ✅ | 출처 표기 + 같은 조건 |

## 3. 모드와 스키매틱 (ContentDB 표기와 설치된 파일의 확인 결과)

ContentDB의 라이선스는 작성자가 직접 적은 값입니다. 설치된 파일의 `LICENSE`, `README`로 교차 확인한 결과를 같이 적었습니다.

### 3-1. 요청하신 10개

| 모드 | 코드 / 미디어 (ContentDB) | 설치된 파일 확인 | 개인 | 상업 | 상업 시 조건과 주의 |
|---|---|---|---|---|---|
| **towns** (tbook) | GPL-3.0 / CC BY-SA 4.0 | `LICENSE`가 GPLv3 | ✅ | ✅ | 배포 시 GPLv3 소스 공개, 미디어는 출처 표기 + BY-SA |
| **mg_villages** (Sokomine) | GPL-3.0 / GPL-3.0 | **`LICENSE` 파일이 배포본에 없음**, `README`에도 없음 | ✅ | ⚠ | 작성자 저장소에서 라이선스와 스키매틱 출처를 확인해야 함 |
| **exploration_catholic_church** (Koatl) | CC-BY-4.0 / CC-BY-4.0 | `LICENSE`는 MIT (코드, 텍스처, 스키매틱 모두 포함한다고 적힘) | ✅ | ✅ | 두 표기가 달라 더 엄격한 CC BY 4.0 기준으로 출처 표기 권장 |
| **nativevillages** (Liil) | MIT / MIT | `LICENSE` MIT | ✅ | ✅ | MIT 고지문 유지 |
| **ruined_structures** (X-DE1) | MIT / CC BY-SA 4.0 | `LICENSE.txt`에 MIT와 CC BY-SA 4.0 | ✅ | ✅ | 미디어는 출처 표기 + BY-SA |
| **simple_ruins** (fruitsnack) | AGPL-3.0 / CC BY-SA 4.0 | AGPL 전문, CC BY-SA 4.0 전문, 글꼴 OFL-1.1 동봉 | ✅ | ✅ | AGPL: 서버로 운영하며 수정했다면 접속자에게 소스 제공. OFL 글꼴 조건 유지 |
| **more_structures** (ClothierEdward) | MIT / CC BY-SA 4.0 | `LICENSE.txt` MIT | ✅ | ✅ | 미디어는 출처 표기 + BY-SA |
| **villages_mtg** (Drix03) | MIT / MIT | `license.md` MIT | ✅ | ✅ | MIT 고지문 유지 |
| **basic_houses** (Sokomine) | GPL-3.0 / CC BY-SA 3.0 | **`README`에 라이선스 없음** | ✅ | ⚠ | 작성자 저장소에서 확인 필요 |
| **castle** (philipbenr) | LGPL-2.1 / LGPL-2.1 | `LICENSE.md`가 "각 하위 모드 폴더에 있다"고만 적음 | ✅ | ✅ | 하위 모드(3-2) 조건을 각각 지킴 |

### 3-2. 함께 설치된 의존 모드

| 모드 | 코드 / 미디어 (ContentDB) | 확인 | 개인 | 상업 | 주의 |
|---|---|---|---|---|---|
| living_villages (tbook) | GPL-3.0 / GPL-3.0 | `LICENSE` GPLv3, `LICENSE-media.md` | ✅ | ✅ | towns와 같음 |
| **mcl_decor** (EmoryNB) | GPL-3.0 이상 / CC BY-SA 4.0 | README: 커튼 소리 1개가 CC BY-NC 4.0 → **CC BY-SA 4.0 소리로 교체함 (7-1)** | ✅ | ✅ (교체 후) | 교체한 소리와 냉장고 소리(CC BY 4.0)의 출처 표기 필요. 교체 전 원본 파일을 쓰면 ❌ |
| handle_schematics (Sokomine) | GPL-3.0 / GPL-3.0 | `README`: 코드 GPLv3, 미디어 CC BY-SA 3.0 | ✅ | ✅ | 배포 시 소스 공개, 미디어 출처 표기 |
| anvil (FaceDeer) | GPL-3.0 / GPL-3.0 | `LICENSE` GPLv3 | ✅ | ✅ | 배포 시 소스 공개 |
| castle_farming, castle_gates, castle_lighting, castle_masonry, castle_shields, castle_tapestries, castle_weapons, crafting_bench, orbs_of_time, ropes (FaceDeer) | MIT / MIT | 각 `LICENSE` MIT | ✅ | ✅ | 일부 하위 폴더 미디어는 CC BY 3.0 또는 CC0 (castle_farming, castle_weapons, orbs_of_time) → 출처 표기 |
| castle_storage (FaceDeer) | MIT / CC BY-SA 3.0 | `LICENSE` MIT | ✅ | ✅ | 미디어는 출처 표기 + BY-SA |
| unifieddyes (mt-mods) | GPL-2.0 (ContentDB) | 저장소 `LICENSE`는 LGPL-2 계열로 보임 | ✅ | ⚠ | 표기 불일치. GPL-2.0 전용이면 GPLv3 결과물과 한 덩어리로 배포하기 곤란할 수 있음 |
| people (Liil) | MIT / CC0 | `LICENSE` MIT | ✅ | ✅ | |
| mobs (TenPlus1, Mobs Redo) | MIT / MIT | `license.txt` MIT와 CC0 | ✅ | ✅ | |
| dungeon_loot_chests (X-DE1) | MIT / MIT | `LICENSE.txt` MIT | ✅ | ✅ | |
| lootchest_modpack (mt-mods) | GPL-3.0 / CC BY 4.0 | `README`: 코드 GPLv3, 리소스 CC BY 4.0 | ✅ | ✅ | 배포 시 소스 공개, 출처 표기 |
| magic_materials (mt-mods) | GPL-3.0 / CC BY 4.0 | ContentDB 표기, README에 라이선스 문단 없음 | ✅ | ⚠ | 저장소 확인 권장 |

## 4. 텍스처 팩과 셰이더

| 자원 | 라이선스 | 확인 | 개인 | 상업 | 상업 시 조건과 주의 |
|---|---|---|---|---|---|
| **Polygonia** (Lukas Reichlin / Lokrates) | CC BY-SA 4.0 | `README.md`에 전체가 CC BY-SA 4.0이라고 적힘 | ✅ | ✅ | 출처 표기, 변경 시 표시, 개작물은 같은 조건. 팩에 들어 있는 타 모드용 이미지의 원본 출처는 개별 확인하지 못함 |
| **Luanti 내장 셰이더 설정 세트** (`luanti.conf`의 설정값 17개) | 엔진 LGPL-2.1 이상. 설정값은 우리가 적은 것이라 별도 권리 없음 | 설치된 `settingtypes.txt`로 이름 확인 | ✅ | ✅ | 엔진 조건과 같음 |
| **voxelibre_shader_preset_port** (QBSteve) | MIT / MIT | `LICENSE` MIT | ✅ | ✅ | MIT 고지문 유지. 내용은 VoxeLibre의 `mcl_weather/skycolor.lua`와 같은 값(그쪽은 GPLv3) |

## 5. 우리가 만든 것과 개발 도구

| 항목 | 라이선스 | 개인 | 상업 | 설명 |
|---|---|---|---|---|
| **`mods/ai_worldgen`** (성곽 생성, 지면 보정, 배치 격자) | GPL-3.0 (`LICENSE` 동봉) | ✅ | ✅ | VoxeLibre API에 의존해 GPLv3로 공개. 배포하면 소스를 같이 줘야 함 |
| `tools/install_open_mods.ps1` 등 설치 스크립트 | 저장소 기본(GPLv3) | ✅ | ✅ | 외부 자원을 복사하지 않고 링크만 만듦 |
| luacheck (정적 검사, 배포물 미포함) | MIT | ✅ | ✅ | |
| Lua 5.4 (단위 테스트용, 배포물 미포함) | MIT | ✅ | ✅ | |
| Qwen이 만든 `castle_qwen.lua` | 생성물, 별도 라이선스 부여 안 함 | ✅ | ⚠ | 비교용 파일. 모델 이용 약관에 따라 상업 이용 조건이 있을 수 있음. 상업 배포 전 제거 권장 (DEC-019) |

### 5-1. 변환기(`converter/`)가 쓰는 파이썬 라이브러리와 데이터 (ORD-026, 2026-12-01)

변환기는 이 저장소의 다른 코드와 같이 **GPL-3.0 (저장소 기본)** 으로 둔다. 아래 외부 요소는 변환기 코드를 배포할 때 함께 받게 되는 것들이다. 라이브러리 코드를 이 저장소에 복사해 넣지 않았고(`requirements.txt` 로 설치), NBT 파서는 직접 작성했다 (DEC-040).

| 자원 | 용도 | 라이선스 | 근거 | 개인 | 상업 | 상업/배포 시 조건 |
|---|---|---|---|---|---|---|
| **numpy** 2.4 | 청크 비트 언패킹, 배열 변환, 조명 계산 (필수) | BSD-3-Clause (휠에 포함된 일부 구성요소: 0BSD, MIT, Zlib, CC0-1.0) | 설치된 패키지 메타데이터 `License-Expression` 에서 확인 | ✅ | ✅ | 배포 시 저작권 고지문과 라이선스 문구 유지. 일부 플랫폼 휠에는 다른 런타임 라이브러리(GCC 런타임 등)가 들어 있을 수 있어, **numpy 를 직접 묶어서 배포**할 때는 휠의 `LICENSES_bundled.txt` 를 함께 제공 |
| **zstandard** (파이썬 패키지, 선택) | Python 3.13 이하에서 맵블록 v29(zstd) 압축 | BSD-3-Clause | PyPI 표기와 프로젝트 저장소 (이 PC 에는 설치하지 않아 **패키지 파일은 직접 확인하지 못함**) | ✅ | ✅ | BSD 고지문 유지. Python 3.14 이상은 표준 라이브러리를 쓰므로 불필요 |
| 파이썬 표준 라이브러리 `compression.zstd` (3.14+), `zlib`, `sqlite3`, `tkinter`, `unittest` | 압축, 월드 DB, 창, 테스트 | PSF License. `compression.zstd` 가 쓰는 libzstd 는 BSD-3-Clause 와 GPL-2.0 이중 라이선스 중 선택 | 파이썬 배포판 문서 | ✅ | ✅ | 파이썬 자체를 묶어 배포하는 경우에만 PSF 고지 필요. tkinter 가 쓰는 Tcl/Tk 는 BSD 계열 |
| **블록 이름 목록** `converter/data/minecraft_blocks.txt` (1311개) | 블록 대응표의 대응 누락 점검 | 이름 목록은 사실 정보. 출처는 misode/mcmeta (마인크래프트 클라이언트 데이터 추출본) | 저장소 이름과 파일 내용 | ✅ | ⚠ | **마인크래프트 데이터의 권리는 Mojang 에 있음.** 이 저장소에는 블록 *이름 문자열*만 있고 텍스처, 모델, 코드는 없다. 배포 전 이름 목록을 직접 만든 목록으로 바꿀지 검토 (7-2 항목 12) |
| **숫자 블록 ID 대응표** `converter/legacy_blocks.json` (1682개, ORD-029) | 1.2~1.12 세이브의 숫자 블록 ID:메타 -> 1.13 블록 이름/상태 변환 ("flattening") | **MIT** (PrismarineJS/minecraft-data 저장소 README 의 `License` 절. 저장소 루트에 별도 `LICENSE` 파일은 없음) | 원본 `data/pc/common/legacy.json`, 고정 커밋 `11fed0c9126d8a4f9a72ee4809f66d996f503688` (2021-04-18 "Add legacy.json 1.12->1.13 mappings"), SHA-256 `0d7aec9a3107a62e322f8839ea2b96d24e2945c461c7aa29c6a77f854609a2e9`. 생성 스크립트 `converter/build_legacy_blocks.py` 가 해시를 검사하고 값 문자열을 그대로 옮김(내용 수정 없음) | ✅ | ⚠ | MIT 고지(출처 minecraft-data, PrismarineJS 기여자) 유지. 내용은 마인크래프트 1.12/1.13 블록 ID 라는 사실 정보로 **마인크래프트 데이터에서 유래**하므로 7-2 항목 12 와 같은 검토 대상. README 에 "출처가 요구하면 라이선스가 바뀔 수 있다"는 문구가 있어 배포 전 재확인 (7-2 항목 14) |
| **VoxeLibre 노드 목록** `converter/data/voxelibre_nodes.tsv` (2536개) | 대응 대상 노드 존재 확인, 조명 특성(빛 통과/햇빛 통과/광원) | VoxeLibre 가 등록한 노드 이름과 속성값을 헤드리스 서버에서 덤프한 사실 정보. VoxeLibre 코드는 GPL-3.0 이상 | `converter/verify/headless_verify.py dump-nodes` | ✅ | ✅ | 데이터는 이름과 숫자뿐 (VoxeLibre 코드/미디어 미포함) |
| 사용자가 변환하는 **마인크래프트 세이브** | 입력 데이터 | 사용자 소유 (맵, 건축물의 저작권은 만든 사람) | - | ✅ | ⚠ | 남이 만든 맵을 변환해 배포하면 원작자 허락이 필요. 변환기는 원본을 수정하지 않고 읽기만 한다 |
| 개발 전용 모드 `converter/verify/lua_mods/mc_convert_verify` | 헤드리스 검증용 (게임플레이 기능 없음, 사용자 월드에 설치되지 않음) | 저장소 기본 (GPL-3.0) | - | ✅ | ✅ | 임시 폴더 복사본에서만 쓰임 |

**GPL/LGPL 조건 요약:** 변환기가 위 라이브러리를 *import* 해서 쓸 뿐 수정/복사하지 않으며 모두 허용형(BSD/PSF/MIT) 라이선스라서, 변환기를 GPL-3.0 으로 배포하는 데 충돌은 없다. 저장소 전체를 GPL-3.0 으로 유지하는 것은 VoxeLibre API 에 의존하는 `mods/ai_worldgen` 때문이며, 변환기는 VoxeLibre 코드를 가져다 쓰지 않는다 (노드 이름 문자열만 참조).

## 6. 상업 배포 체크리스트

1. `mcl_decor`를 빼거나 `mcl_decor_curtain.ogg`를 교체한다.
2. `mg_villages`, `basic_houses`, `unifieddyes`, `magic_materials`는 작성자 저장소에서 라이선스를 확인하거나 대체 모드를 쓴다.
3. 배포물에 `CREDITS`/`LICENSES`를 넣어 출처 표기를 한다 (CC BY, CC BY-SA, MIT 고지문).
4. GPL, LGPL, AGPL 모드는 배포할 때 소스를 같이 제공한다. 서버에서 AGPL 모드를 수정해 쓰면 접속자에게 소스 링크를 제공한다.
5. Polygonia를 서버에서 쓰면 플레이어 PC로 내려가므로 CC BY-SA 4.0 표기를 같이 제공한다.
6. 게임 이름, 로고는 "마인크래프트"와 혼동되지 않게 하고, VoxeLibre라는 출처를 밝힌다.
7. `castle_qwen.lua`와 `/spawn_castle_qwen` 명령은 상업 배포에서 제외한다.

## 7. 조치 기록과 추후 검토 목록 (ORD-023)

### 7-1. 조치: mcl_decor의 비상업(CC BY-NC) 커튼 소리 교체 (완료, 2026-11-26)

| 항목 | 내용 |
|---|---|
| 문제 | `mcl_decor/sounds/mcl_decor_curtain.ogg` 가 Mr_Alden의 소리(Freesound 365700)를 쓴 **CC BY-NC 4.0** 파일 |
| 대체 | VoxeLibre에 들어 있는 `mcl_sounds_cloth.1.ogg` (Alecia Shepherd, SnowSong 사운드 팩, OpenGameArt, **CC BY-SA 4.0**) |
| 방법 | 새 모드 코드 없이 **같은 이름의 파일만 교체**. 원본은 `third_party/extra_mods/_zips` 의 내려받은 압축 파일에 그대로 남아 있음 |
| 재현 | `tools/install_open_mods.ps1` 가 원본(SHA256 `D6306CC6…F9460`)을 감지하면 자동으로 다시 교체. 교체본 SHA256 `5DD169CA…AE934` |
| 교체 후 상업 이용 | ✅ 이 파일 때문에 막히는 부분은 없어짐. 대신 **Alecia Shepherd (CC BY-SA 4.0) 출처 표기와 같은 조건 공유**가 필요 (`CREDITS.md` 에 기록) |
| 소리 차이 | 커튼 소리가 천 문지르는 소리(약 9KB)로 바뀜. 길이와 느낌은 다름. 마음에 들지 않으면 다른 CC0 소리로 바꾸기만 하면 됨 |
| 의도적으로 그대로 둔 것 | 냉장고 열림, 닫힘 소리는 CC BY 4.0이라 상업 이용 가능 (출처 표기 필요). `mcl_decor`의 다른 이미지와 소리는 BY-SA/BY |

이 교체는 **라이선스 조건을 맞추는 조치**입니다. 이 교체본과 모드를 함께 배포하면 해당 소리에는 출처 표기가 따라붙습니다. "퉁치기"로 문제를 없앤 것이 아니라, 비상업 조건을 상업 이용 가능한 조건의 파일로 바꾼 것입니다.

### 7-2. 나중에 추가로 검토할 항목

| # | 항목 | 해야 할 일 | 필요한 시점 |
|---|---|---|---|
| 1 | `mg_villages` 라이선스 파일 없음 | 작성자 저장소에서 `LICENSE`와 스키매틱 출처 확인. 필요하면 대체 모드로 교체 | 상업 배포 전 |
| 2 | `basic_houses` README에 라이선스 없음 | 저장소에서 확인 | 상업 배포 전 |
| 3 | `unifieddyes` GPL-2.0(ContentDB) 대 LGPL-2(저장소) | 어느 쪽이 맞는지 확인. GPL-2.0 전용이면 GPLv3와 결합 문제 검토 | 배포 전 |
| 4 | `magic_materials` README에 라이선스 문단 없음 | 저장소 확인 | 상업 배포 전 |
| 5 | `exploration_catholic_church` CC-BY-4.0(ContentDB) 대 MIT(저장소) | 작성자에게 확인하거나 더 엄격한 CC BY 4.0 기준 유지 | 배포 전 |
| 6 | Polygonia 안의 타 모드용 이미지 출처 | 개별 원본 확인. 문제 이미지는 제외 | 상업 배포 전 |
| 7 | VoxeLibre 음악 (Jordach 주크박스 음악) 라이선스 | `CREDITS.md`와 원 저장소 확인 | 상업 배포 전 |
| 8 | 번들 글꼴 3종과 `.lua` 주석에만 적힌 라이선스 | 내용 확인 | 배포 전 |
| 9 | `castle_qwen.lua` 등 Qwen 생성물 | 모델 이용 약관 확인 또는 제거 (DEC-019) | 상업 배포 전 |
| 10 | 마인크래프트와의 유사성 (이름, 로고, 화면 구성) | 상표/트레이드 드레스 검토. 필요하면 전문가 상담 | 상업 배포 전 |
| 11 | 이 문서 전체 | 변호사나 라이선스 전문가 검토 | 상업 서비스 결정 시 |
| 12 | 변환기의 마인크래프트 블록 이름 목록(`minecraft_blocks.txt`, misode/mcmeta 출처)과 마인크래프트 이름을 쓴 대응표 (ORD-026) | 직접 만든 목록으로 교체할지, 사실 정보로 보고 유지할지 판단. 표 5-1 참고 | 변환기를 외부에 배포하기 전 |
| 13 | `zstandard` 패키지는 이 PC 에 설치하지 않아 라이선스 파일을 직접 확인하지 못함 (ORD-026) | Python 3.13 이하에서 쓸 때 PyPI 패키지의 `LICENSE` 확인 | 3.13 이하 환경에서 배포할 때 |
| 14 | 변환기의 숫자 블록 ID 대응표 `converter/legacy_blocks.json` (minecraft-data `legacy.json`, ORD-029). MIT 표기가 README 에만 있고 `LICENSE` 파일이 없음 | 배포 시 MIT 고지문과 출처를 함께 넣고, 최신 minecraft-data README 의 라이선스 절을 다시 확인. 항목 12 와 함께 판단 | 변환기를 외부에 배포하기 전 |

## 8. 이 조사의 한계

- 조사 방법: ContentDB API로 라이선스 표기를 받고, 설치된 모드 폴더의 `LICENSE`, `README` 등 텍스트 문서를 자동으로 검색했습니다. "비상업", "BY-NC", "All rights reserved" 같은 표현이 있는지 모든 텍스트 문서에서 찾았습니다. 그 결과 위 `mcl_decor` 한 곳만 비상업 조건이 확인됐습니다.
- **텍스처, 소리 파일 자체의 개별 출처는 전부 확인하지 못했습니다.** 문서에 적히지 않은 파일은 알 수 없습니다. Polygonia와 VoxeLibre 전체 미디어, Jordach의 음악이 해당됩니다.
- `.lua` 파일 안의 주석에만 적힌 라이선스는 검색하지 않았습니다.
- ContentDB 표기와 저장소 파일이 서로 다른 모드는 위 표에서 ⚠로 표시했습니다. 이런 모드는 작성자에게 직접 확인하는 것이 가장 정확합니다.
- 번들 글꼴은 파일 이름으로만 확인했고 내용은 열어 보지 않았습니다.
- 상업 서비스가 목표라면, 위 ⚠ 항목과 이 문서의 결론을 변호사나 라이선스 전문가에게 한 번 확인받는 것을 권합니다.
