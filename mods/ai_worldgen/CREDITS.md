# CREDITS

외부 자원을 가져올 때마다 이 표에 출처, 작성자, 라이선스, URL을 기록한다. (요건서 2.2 원칙 2)
라이선스가 불명확하거나 NC(비상업) 조건이 붙은 자원은 사용하지 않는다.

## 이 모드에 포함된 외부 자원

현재 없음. `ai_worldgen` 의 코드는 모두 이 프로젝트에서 새로 작성했다. 텍스처, 스키매틱, 사운드는 포함하지 않는다.

## 함께 설치해 쓰는 외부 모드 (번들하지 않음, ContentDB 에서 내려받아 별도 연결)

`tools/install_open_mods.ps1` 로 Luanti 에 연결한다. 이 저장소에는 포함하지 않는다. 라이선스는 ContentDB 표기(작성자 자기 신고)이며, 재배포 전에 각 저장소의 LICENSE 로 다시 확인한다. (DEC-034)
위치: https://content.luanti.org/packages/작성자/모드이름/

| 모드 | 용도 | 코드 / 미디어 라이선스 | 게임 |
| --- | --- | --- | --- |
| tbook/towns (+ living_villages, EmoryNB/mcl_decor) | 중세/로마 마을 생성 | GPL-3.0 / CC-BY-SA-4.0 | VoxeLibre |
| Sokomine/mg_villages (+ handle_schematics) | 마을과 건물 스키매틱 | GPL-3.0 / GPL-3.0 | 양쪽 |
| Sokomine/basic_houses | 단순한 집 군락 | GPL-3.0 / CC-BY-SA-3.0 | 양쪽 |
| Koatl/exploration_catholic_church | 대성당 스키매틱 | CC-BY-4.0 / CC-BY-4.0 | 양쪽 |
| Liil/nativevillages (+ Liil/people, TenPlus1/mobs) | 원주민 마을 | MIT / MIT, CC0 | Minetest Game |
| X-DE1/ruined_structures (+ dungeon_loot_chests) | 폐허 | MIT / CC-BY-SA-4.0 | Minetest Game |
| fruitsnack/simple_ruins | 폐허, 난파선 | AGPL-3.0 / CC-BY-SA-4.0 | Minetest Game |
| ClothierEdward/more_structures (+ lootchest_modpack, magic_materials) | 추가 구조물 | MIT / CC-BY-SA-4.0 (lootchest, magic_materials: GPL-3.0 / CC-BY-4.0) | Minetest Game |
| Drix03/villages_mtg | 지형 적응형 마을 | MIT / MIT | Minetest Game |
| philipbenr/castle (+ FaceDeer 성 모드 12종, unifieddyes) | 성 건축용 블록 | LGPL-2.1 (castle), MIT, GPL-3.0 (anvil), GPL-2.0 (unifieddyes) | Minetest Game |
| Lokrates/polygonia (텍스처 팩) | 블렌더로 만든 256px 텍스처(일부 512px 이상), `mcl_` 이미지 113장 | CC-BY-SA-4.0 / CC-BY-SA-4.0 | 양쪽 |
| QBSteve/voxelibre_shader_preset_port | VoxeLibre 셰이더 프리셋(그림자, 체적광, 노출, 채도)을 다른 게임에서 켬 | MIT / MIT | Minetest Game |
| Alecia Shepherd, `mcl_sounds_cloth.1.ogg` (VoxeLibre 에 포함, SnowSong 사운드 팩) | `mcl_decor` 의 비상업(CC BY-NC) 커튼 소리를 대체 (DOCS/LICENSES.md 7-1) | CC BY-SA 4.0 | VoxeLibre |
| Minetest Game | `default` 등 기본 게임 | LGPL-2.1 / CC-BY-SA-3.0 (혼재) | - |

## 참조만 하고 번들하지 않는 자원

| 자원 | 용도 | 작성자 | 라이선스 | URL |
| --- | --- | --- | --- | --- |
| Luanti 엔진 | 실행 환경, `lua_api.md` 로 API 확인 | Luanti 팀 | LGPL 2.1 이상 (엔진) | https://www.luanti.org |
| VoxeLibre | 베이스 게임, 노드 이름과 등록 방식 확인 (소스 읽기만 함, 코드 복사 없음) | VoxeLibre 기여자 | 코드 GPLv3, 미디어는 CC 계열 혼재 | https://github.com/VoxeLibre/VoxeLibre |

## 개발 도구 (배포물에 포함되지 않음)

| 도구 | 용도 | 라이선스 | URL |
| --- | --- | --- | --- |
| luacheck | 정적 검사 | MIT | https://github.com/lunarmodules/luacheck |
| Lua 5.4 | 단위 테스트 실행 (코드는 Lua 5.1 문법 유지) | MIT | https://www.lua.org |

## 라이선스

이 모드는 VoxeLibre API 에 의존하므로 GPLv3 로 공개한다. `LICENSE` 파일 참고.
마인크래프트 상표와 에셋은 사용하지 않는다.
