# Fewshot 출시 준비

Fewshot: AI Photo Sorter (번들 ID `com.minhyeong.albumate`) 1.0을 App Store에 올리기 위한 자료와 순서.
자동으로 만드는 것은 스크립트로, 계정이 필요한 것은 수동 체크리스트로 나눴다.

| 자료 | 위치 | 만드는 방법 |
| --- | --- | --- |
| 스토어 문구 35개 언어 (이름·부제·설명·키워드·프로모션) | `fastlane/metadata/<언어>/` | en-US·ko를 원문으로 에이전트가 현지화, `scripts/check_metadata.py`로 검사 |
| 심사 메모·연락처 | `fastlane/metadata/review_information/` | 직접 작성 |
| 인앱 결제 상품 (ID·가격·현지화 문구) | [in-app-purchases.md](in-app-purchases.md) | App Store Connect에 그대로 입력 |
| 스크린샷 (6.9인치) | `fastlane/screenshots/<언어>/` | `scripts/screenshots.sh` (git에 넣지 않음) |
| 스크린샷용 사진 (CC0·PD) | `release/screenshots/photos/` | `scripts/fetch_screenshot_photos.py` 후보 → 눈으로 골라 assemble (git에 넣지 않음) |
| 소개·개인정보처리방침·지원 페이지 | `release/site/` → `goyo-drive/goyo-drive.github.io`의 `fewshot/` (GitHub Pages, `scripts/publish_site.sh`) | 직접 작성, 공개 저장소로 배포 |
| App Store 개인정보 라벨 답안 | [app-privacy.md](app-privacy.md) | AdMob 공개 자료 기준 |
| No-More-Slops 지표·PR 초안 | [metrics.md](metrics.md), [no-more-slops-pr.md](no-more-slops-pr.md) | |
| 출시 전 점검 | `scripts/release_preflight.sh [--archive]` | |

## 순서

### 1. 계정·콘솔 (수동)
- [ ] **App Store Connect › 앱 추가**: 이름 `Fewshot: AI Photo Sorter`, 기본 언어 영어(미국), 번들 ID `com.minhyeong.albumate`, SKU `albumate-ios`.
  이름이 이미 쓰이면 `Fewshot – AI Photo Sorter`처럼 바꾸고 `fastlane/metadata/*/name.txt`도 맞춘다.
- [ ] **계약·세금·은행** (유료 앱 계약). 인앱 결제에 필요하다.
- [ ] **인앱 결제 상품** (`Config/Fewshot.storekit`과 같게)
  - 구독 그룹 `Fewshot Pro`: `com.minhyeong.albumate.pro.monthly` (월 ₩2,900), `com.minhyeong.albumate.pro.yearly` (연 ₩19,000, 7일 무료 체험)
  - 비소모품: `com.minhyeong.albumate.pro.lifetime` (₩39,000)
  - 상품마다 표시 이름·설명과 심사용 스크린샷(Pro 화면)을 넣는다.
- [ ] **AdMob**: 앱 추가(iOS) → 앱 ID와 네이티브 광고 단위 ID를 `Config/App.xcconfig`에 넣는다. 개인정보 및 메시지에서 GDPR 동의 메시지와 IDFA 안내 메시지를 만든다.
- [ ] **app-ads.txt**: AdMob이 주는 한 줄을 개발자 웹사이트 **도메인 루트**에 둔다. 공개 페이지는 스튜디오 조직 `goyo-drive`의 `goyo-drive.github.io` 저장소(도메인 루트)에 있으므로, 그 저장소 맨 위에 `app-ads.txt`를 한 번 올리면 이 조직의 모든 앱에 적용된다. 개인 블로그(`gogoymh.github.io`)와는 분리돼 있다.

### 2. 자동 생성·점검
```bash
# 스크린샷 (모델 파일 필요, 35개 언어 약 1~2시간)
FEWSHOT_MODEL_PATH=/path/embeddinggemma-2-text-vision-440m.litertlm scripts/screenshots.sh
# 점검 + Release 아카이브
scripts/release_preflight.sh --archive
```

### 3. 업로드
App Store Connect API 키 하나로 빌드와 스토어 자료(35개 언어 문구, 스크린샷 210장, 심사 정보)를 올린다. 심사 제출은 App Store Connect에서 직접 누른다.
- [ ] **API 키**: App Store Connect › 사용자 및 액세스 › 통합 › App Store Connect API › 키 생성(역할 "앱 관리"). Issuer ID, 키 ID, `.p8` 파일(한 번만 받을 수 있음)을 보관한다. `.p8`은 git에 넣지 않는다(`.gitignore`).
- [ ] **심사 연락처 전화번호**: `fastlane/metadata/review_information/phone_number.txt`를 로컬에만 만든다 (App Store Connect 필수 항목, 예: `+82 10-1234-5678`). 이 파일은 git에 넣지 않는다.
- [ ] fastlane 설치: `brew install fastlane`
- 서명: 키체인의 **Apple Distribution** 인증서(Xcode › Settings › Accounts › Manage Certificates에서 생성)와 API로 만든 App Store 프로파일 **"Albumate App Store"**(2027-10-18 만료)로 직접 서명한다(`release/ExportOptions.plist`). 앱 관리 역할의 API 키로는 Xcode 자동 서명(클라우드 인증서·프로파일 자동 생성)이 막혀 있기 때문이다.
```bash
export ASC_KEY_ID=… ASC_ISSUER_ID=… ASC_KEY_PATH=~/keys/AuthKey_….p8
scripts/upload_appstore.sh build      # build/Fewshot.xcarchive 서명·업로드 (배포 인증서는 Xcode가 자동 관리)
scripts/upload_appstore.sh metadata   # fastlane deliver (fastlane/Deliverfile)
```
- 업로드한 빌드는 TestFlight에서 처리(10~30분)된 뒤 버전 페이지의 "빌드"에서 고른다.
- [ ] 앱 개인정보: [app-privacy.md](app-privacy.md)대로 입력.
- [ ] 연령 등급: 모든 항목 "없음", 광고 "있음" → 4+ 예상.
- [ ] 가격 및 사용 가능 여부: 무료. **중국 본토는 제외**한다 (ICP 비안 번호가 없으면 심사가 막힌다).
- [ ] 수출 규정: `ITSAppUsesNonExemptEncryption = NO`가 Info.plist에 있어 따로 묻지 않는다.
- [ ] 심사 메모: `fastlane/metadata/review_information/notes.txt`.
- [ ] 첫 버전은 인앱 결제 상품을 **앱 버전과 함께 심사 제출**해야 한다 (버전 페이지의 인앱 결제 항목에서 선택).

### 4. 출시 후
- [ ] `release/site/index.html`의 App Store 버튼에 실제 링크를 넣고 다시 배포한다.
- [ ] [metrics.md](metrics.md)의 기준선 기록, No-More-Slops PR 제출.

## 심사에서 걸리기 쉬운 것 (반영 완료)
- 구독: Pro 화면에 자동 갱신 고지와 이용약관(Apple 표준 EULA)·개인정보처리방침 링크 (가이드라인 3.1.2)
- 구매 복원 버튼 (설정, Pro 화면)
- 사진·카메라·마이크·추적 권한 설명 문구 35개 언어
- 광고 카드에 "광고" 표시, AdMob 네이티브 광고 검사기 경고 해결
- 모델 다운로드 전 용량 안내와 확인 (388MB), 사진은 기기 밖으로 나가지 않음

## 1.0 (9) 반려와 대응 (2026-10-30 심사, iPad Air 11-inch)
| 가이드라인 | 지적 | 대응 (1.0 (10)) |
| --- | --- | --- |
| 4 디자인 | 첫 화면이 잘림. iPad에서 iPhone 앱은 375×667pt 창으로 열린다 | 온보딩 화면이 낮으면 그림부터 빼고, 그래도 넘치면 스크롤한다. 창 버튼이 눈금자를 가리지 않게 위 여백을 둔다 |
| 5.1.1(iv) 권한 | 권한 요청 전 버튼이 'Allow Photo Access', 거부 뒤 다시 허용을 권함 | 버튼은 'Continue'. 거부해도 온보딩이 넘어가고, 분류·갤러리 탭은 접근이 없다는 사실과 설정 링크만 보여 준다. 카메라도 방금 거부했으면 알림을 띄우지 않는다 |
| 5.1.1(i)·5.1.2(i) 제3자 AI | 제3자 AI 서비스로 데이터를 보내는지 | 보내지 않는다고 답장하고 심사 메모에 적는다. 모델 화면 문구에도 모델 출처와 사진이 어디로도 가지 않는다는 것을 넣었다 |
| 5.2.5 상표 | 부제에 'iPhone' | ja·th·vi·zh-Hans·zh-Hant 부제에서 뺐다. `scripts/check_metadata.py`가 이름·부제·키워드의 Apple 제품명을 막는다 |
| 2.1 ATT | ATT 요청을 찾지 못함 | 튜토리얼이 끝나면 바로 묻는다. 실제 기기에서 새로 설치해 ATT가 뜨는 화면을 녹화해 답장에 첨부한다 |

확인: `xcodebuild test -scheme Fewshot -destination 'platform=iOS Simulator,name=iPad Air 11-inch (M4)' -only-testing:FewshotUITests/WalkthroughUITests/testDeniedPhotoAccessThenTrackingPrompt` (앱을 지운 상태에서)
