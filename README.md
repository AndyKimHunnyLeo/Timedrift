# Timedrift

A menu-bar macOS app that quietly tracks where your time goes — app by app,
site by site — and shows you a weekly report.

메뉴바에서 조용히 돌아가며, 어떤 앱과 사이트에 시간을 썼는지 자동으로 기록하고
주간 리포트로 보여주는 macOS 앱입니다.

---

## What it does / 무엇을 하나요

- **Auto-tracks** the active app and window title every 5 seconds. Idle time
  (no input ≥ 3 min) is excluded automatically.
- **Per-site time** for Safari and Chrome — see exactly how much
  `youtube.com` vs `github.com` actually got.
- **Auto-classify** activity into `work` / `play` / `neutral` via priority
  rules. Unclassified apps and sites show up in a list with one-click
  category assignment.
- **Daily dashboard** with category totals, top apps, top sites, and
  category drill-down (tap a card to see what made it up).
- **Weekly report** with heatmap, deep-work sessions, fragmentation score,
  and newcomers/departed apps. Optional notification when the week's
  report is ready.

---

- 활성 앱과 윈도우 제목을 5초마다 자동 기록. 3분 이상 입력이 없으면 idle로
  처리해 시간에서 제외합니다.
- Safari, Chrome의 **사이트별 사용 시간** 추적 — `youtube.com`과
  `github.com`에 각각 얼마나 썼는지 확인할 수 있습니다.
- 우선순위 규칙으로 활동을 `work` / `play` / `neutral`로 **자동 분류**합니다.
  분류되지 않은 앱·사이트는 따로 보여줘서 클릭 한 번으로 카테고리를 지정할
  수 있습니다.
- 카테고리 합계, 앱·사이트 랭킹, 카테고리 드릴다운(카드 탭 시 구성 내역)이
  포함된 **일일 대시보드**.
- 히트맵, 딥워크 세션, 집중도 점수, 신규/이탈 앱 분석을 담은 **주간 리포트**.
  리포트가 준비되면 알림을 보낼지 선택할 수 있습니다.

---

## Requirements / 요구 사항

- macOS 13 (Ventura) or later
- Xcode 15+ (for building from source)

---

## Install & run / 설치·실행

```bash
./scripts/setup-codesign-identity.sh   # first time only / 최초 1회만
./scripts/install-and-run.sh
```

The first script creates a stable self-signed `Timedrift Dev` cert in your
local keychain so macOS doesn't ask for permissions every time you rebuild.
The second installs `Timedrift.app` to `~/Applications` and launches it.

첫 번째 스크립트는 로컬 키체인에 안정적인 self-signed 인증서를 생성합니다
(재빌드할 때마다 macOS가 권한을 다시 묻는 걸 방지). 두 번째 스크립트는
`~/Applications`에 설치하고 실행합니다.

---

## Permissions / 권한

On first launch macOS will prompt for:

| Permission | Required for |
|---|---|
| **Accessibility** | Reading the active window's title |
| **Automation** (Safari, Chrome) | Reading the active tab's URL (optional — per-site tracking won't work without it, but the app still works) |

첫 실행 시 macOS가 다음 권한을 요청합니다:

| 권한 | 용도 |
|---|---|
| **손쉬운 사용 (Accessibility)** | 활성 윈도우 제목 읽기 |
| **자동화 (Safari, Chrome)** | 활성 탭 URL 읽기 (선택 사항 — 거부해도 앱은 동작하지만 사이트별 추적은 불가) |

Timedrift never sends data anywhere. Everything stays in a local SQLite DB
at `~/Library/Application Support/Timedrift/`.

Timedrift는 데이터를 외부로 전송하지 않습니다. 모든 기록은
`~/Library/Application Support/Timedrift/`의 로컬 SQLite DB에 저장됩니다.

---

## Development / 개발

The Xcode project is generated from `project.yml` — `Timedrift.xcodeproj` is
gitignored.

```bash
xcodegen generate                                    # regenerate project
xcodebuild -scheme Timedrift -destination 'platform=macOS' test
```

Tests use GRDB's in-memory SQLite — no mocks, no fixtures. See
`TimedriftTests/QueriesTests/` for the pattern.

`Timedrift.xcodeproj`는 gitignore되어 있고 `project.yml`로부터 생성됩니다.
파일을 추가·삭제한 뒤에는 반드시 `xcodegen generate`를 실행하세요.

테스트는 GRDB의 in-memory SQLite를 사용합니다 — 모킹 없이 실제 DB로 돌아갑니다.
패턴은 `TimedriftTests/QueriesTests/`를 참고하세요.

---

## License / 라이선스

Personal project. No license declared yet — all rights reserved.

개인 프로젝트입니다. 라이선스 미정 — All rights reserved.
