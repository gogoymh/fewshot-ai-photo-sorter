# No-More-Slops PR 초안

- **저장소:** Pseudo-Lab/no-more-slops
- **브랜치:** `auto-application/app-store-release` (로컬 커밋, 아직 푸시 안 함)
- **추가 파일:** `skills/app-store-release/`, `examples/app-store/albumate/`
- **남은 일:** 출시 후 App Store 링크, 1주차 지표, 동료 리뷰 링크를 채운다. README의 제작 스킬 표에 한 줄을 추가한다.

---

## 제목
[Auto-Application] Albumate 출시 준비와 app-store-release skill

## 본문

### 결과물
- **Albumate: AI Photo Sorter** (iOS) — App Store: _출시 후 링크_
- **대상 사용자:** 사진이 수천 장 쌓였지만 정리를 미루는 iPhone 사용자
- **해결하려는 문제:** 사진을 한 장씩 판단하는 정리는 끝나지 않는다. 몇 장만 직접 분류하면 기기 안의 AI가 나머지를 분류하고, 사용자는 넘기며 검토만 한다. 사진은 업로드하지 않는다.
- **공개 페이지:** https://goyo-drive.github.io/albumate/ · [개인정보처리방침](https://goyo-drive.github.io/albumate/privacy/) · [지원](https://goyo-drive.github.io/albumate/support/)

### 제작 시스템
- `skills/app-store-release/`: 기능이 완성된 iOS 앱을 제출 직전 상태로 만드는 skill
  - 심사 반려 요인부터 앱에서 고친다 (구독 고지와 약관 링크, 구매 복원, 권한 문구, 수출 규정, 광고 표시)
  - 앱이 지원하는 모든 언어로 스토어 문구를 만들고 검사한다 (`check_metadata.py`)
  - 코드의 실제 데이터 흐름에서 개인정보처리방침과 App Privacy 답안을 만든다
  - UI 테스트로 언어별 6.9인치 스크린샷을 만든다. 사진은 CC0/PD 후보를 시트로 보고 고른다 (`fetch_screenshot_photos.py`)
  - 이름 후보의 동명 앱 확인 (`app_name_check.py`), 번역 누락 검사 (`check_strings.py`)
  - 플랫폼 집계만으로 실사용 지표를 정의한다 (`references/metrics.md`)
- `examples/app-store/albumate/`: 이 skill을 Albumate에 적용한 입력과 재현 방법
- 커밋: _푸시 후 해시_

### 재현 방법
`examples/app-store/albumate/README.md`의 순서. 환경: macOS, Xcode 26.6, iOS 26.5 시뮬레이터, Python 3.12 + Pillow, Claude Opus 5.5 (Claude Code).
한계: 현지화 문구와 사진 고르기는 실행마다 달라질 수 있고, 사진 검색 결과도 시간에 따라 바뀐다. App Store Connect 계정 작업(앱 등록, 계약, 상품, 업로드)은 수동이다.

### 개선 근거
- **문제:** 앱은 기기에서 동작했지만, 제출하려면 35개 언어 스토어 문구·스크린샷, 정책 페이지, 개인정보 라벨, 심사 대응이 필요했다. 매주 앱을 내려면 이 과정을 반복할 수 있어야 한다.
- **가설:** 출시 준비를 검사 가능한 산출물(문구 파일, 스크린샷 스크립트, 점검 스크립트)로 바꾸면 다음 앱에서는 사람 작업이 계정 작업만 남는다.
- **측정:** _1주차 기준선 — D7 유지율, 처리량 추정(광고 노출 × 12 / 활성 기기), 충돌률, Pro 전환율, 평점. 분모·표본은 앱 저장소 release/metrics.md_
- **다음 과제:** 스크린샷 캡션·프레임 자동화, 출시 후 지표 수집 자동화, 앱 안 퍼널(미측정)을 개인정보를 지키며 재는 방법 검토

### 동료 PR 리뷰
- _리뷰 링크_

이 결과물은 가짜연구소(Pseudo Lab) No-More-Slops 그룹 활동의 일환으로 제작되었습니다.
