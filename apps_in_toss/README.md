# 얼음 위의 작은 상점 (FrostCamp) — 앱인토스(Apps in Toss) 전용 패키지

원본 Godot 프로젝트(`../frost_camp/`, `../project.godot`, `../export_presets.cfg`, `../build/`)를 **전혀 수정하지 않고**, 앱인토스 규격(`@apps-in-toss/web-framework` v3.11.0)에 맞춰 최적화·SDK 연동·`.ait` 번들링을 수행하는 독립 빌드 폴더입니다.

## 포함된 최적화 및 앱인토스 규격 대응

1. **용량·로딩 최적화 (원본 66.3MB → 46.5MB 비압축 / `.ait` 16.6MB 압축)**
   - 스테이징(`.godot_stage/`) 단계에서만 중복 고폴리 겨울 모델 17종을 제거하고 기존 `-low.glb` 모델을 사용하도록 자동 치환합니다.
   - 겨울 모델 텍스처 21종을 Lossy WebP(최대 512px)로 재압축하고, `bgm.wav`를 모바일용 모노 22.05kHz 압축 루프로 경량화해 `index.pck`를 **28.28MB → 8.50MB**로 줄였습니다.
   - 싱글 스레드(`variant/thread_support=false`) + `gl_compatibility`(WebGL 2.0)로 내보내 `SharedArrayBuffer` / COOP·COEP 제약을 피합니다.
   - 앱인토스 번들 제한(**비압축 100MB 이하**)을 넉넉히 충족합니다.

2. **앱인토스 Web Framework v3 SDK 연동 (`src/tossBridge.ts`, `godot_overlay/ait_bridge.gd`)**
   - **사운드 검수 대응:** `src/audioGuard.ts`에서 WebAudio `AudioContext`를 감시하고 Godot `AitBridge`와 이중 연동해, 백그라운드/비활성화 전환 시 **즉시 음소거·일시정지·자동 저장**, 포그라운드 복귀 시 정상 복구됩니다. 시작 화면과 일시정지 메뉴에 **사운드 On/Off 토글**이 들어 있습니다.
   - **Safe Area & 닫기 버튼 회피:** `SafeArea.get()` / `SafeArea.subscribe()` + CSS `env(safe-area-inset-*)`를 Godot UI(HUD, 일시정지 버튼, 시작 화면)에 반영하고, 토스 우측 상단 닫기 버튼 영역과 일시정지 버튼이 겹치지 않게 여백을 확보했습니다.
   - **모바일 게임 UX:** `Screen.setIosSwipeBack({ isEnabled: false })`(가상 조이스틱 충돌 방지), `Screen.setAwakeMode({ enabled: true })`, `Screen.setOrientation({ type: 'landscape' })`를 적용하고 화면 이탈 시 원복합니다.
   - **시스템 뒤로가기 & 종료:** `graniteEvent('backEvent')`를 구독해 게임 중에는 일시정지 메뉴를 열고, 타이틀/일시정지에서는 `Screen.close()`로 안전하게 종료할 수 있습니다.
   - **데이터 유지:** `User.getAnonymousKey()`로 로그인 팝업 없이 익명 키를 발급받아 `Storage`에 최고 기록·사운드 설정·이어하기 저장을 백업/복원합니다.
   - **토스 게임센터 리더보드:** 탈출 시 `Game.setLeaderboardScore()`로 기록을 제출하고, 타이틀/결과 화면에서 `Game.openLeaderboard()`를 호출합니다.
   - **햅틱:** 벌목·곰 처치·구매·고용·습격 경고·탈출 시 `Device.triggerHaptic()`으로 가벼운 진동 피드백을 제공합니다.
   - **등급 및 라이선스 표기:** 로딩 화면·타이틀 좌측 상단에 이용등급 배지를 표시하고, 외부 링크 없는 인앱 크레딧/라이선스 모달(`godot_overlay/ait_credits.gd`)을 제공합니다.

## 빌드 방법

```bash
cd apps_in_toss
npm install

# 전체 빌드 (원본 스테이징 → 최적화 Godot 웹 익스포트 → 타입체크 → Vite 빌드 → .ait 생성)
npm run build:all

# 번들 무결성·용량·원본 미훼손 검증
npm run verify
```

> Godot 실행 파일 경로가 기본값(`C:\Users\JUNGLE\Godot\Godot_v4.7.2-stable_win64_console.exe`)과 다르면 `GODOT_BIN` 환경변수로 지정할 수 있습니다.

## 토스 출시 전 수정할 항목 (콘솔 등록 값)

1. **`apps-in-toss.config.ts`의 `appName`**
   - 앱인토스 개발자 콘솔에서 생성한 미니앱 ID와 동일하게 맞춰 주세요 (현재 기본값: `frost-camp`).
2. **`src/config.ts`의 `ageRating` / `ageRatingCode`**
   - 게임물관리위원회(GRAC) 심의 또는 자체등급분류 결과를 받은 뒤 `ageRatingCode`(예: `CC-NP-261130-001`)를 채우고 `npm run build:all`을 다시 실행하세요.
3. **리더보드 방식 (`src/config.ts`의 `leaderboardMode`)**
   - 기본값 `'score'`는 빨리 탈출할수록 점수가 높습니다(`max(100, 3600 - 소요초)`). 콘솔 리더보드를 오름차순(짧은 시간 우선)으로 만들었다면 `'seconds'`로 바꾸세요.
4. **샌드박스 테스트 및 업로드**
   - 생성된 `apps_in_toss/frost-camp.ait` 파일을 앱인토스 콘솔에 업로드해 샌드박스 QR로 실기기(iOS/Android) 테스트 후 검수를 요청하거나, 토큰 등록 후 `npx ait deploy`로 배포할 수 있습니다.
