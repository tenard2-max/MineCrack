# 기능 요청 / 오류 환류 프롬프트 템플릿 (요건서 12.2, 12.3)

## 기능 요청 (예: 성곽)

컨텍스트 팩 뒤에 이어서 붙인다.

```text
요청: structures.lua의 structures.castle(ctx, origin, opts)를 작성하세요.
- geometry.lua의 fill_box, fill_hollow_box, battlements, spiral_stair, carve_box, arch, cylinder_tower,
  pyramid_roof 만 사용 (새 헬퍼가 필요하면 먼저 시그니처만 제안하고 구현은 하지 말 것)
- 규모는 opts.size(기본 40), opts.height(기본 25)
- 코너 망루 4, 성문(opts.facing 으로 회전), 중앙 성채 3층, 창문(유리), 횃불
- 계단/횃불 방향은 ctx.param2 에 기록
- 쓴 범위 {minp, maxp}를 반환
- 좌표는 origin 기준 상대좌표로 작성하고 회전 변환은 로컬 함수 하나로 처리
- 파일은 structures.lua 1개만, 완전한 코드로
```

## 오류 환류

```text
아래 함수에서 다음 오류가 발생했습니다. 원인을 설명하고 해당 함수만 수정해 주세요.
[에러 로그 발췌: debug.txt 의 ERROR/WARNING 줄과 스택트레이스만]
[문제 함수 코드]
[기대 동작 / 실제 동작]
```

## 받은 코드를 적용하는 순서 (요건서 4.2)

1. Cursor 에서 지정 파일에 붙여넣기
2. `tools\bin\luacheck.exe .` 와 `lua mods/ai_worldgen/tests/run.lua`
3. `powershell -File tools\run_selftest.ps1` (헤드리스 통합 테스트)
4. 인게임 확인 후 커밋
