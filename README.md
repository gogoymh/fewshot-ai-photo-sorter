# Fewshot: AI Photo Sorter

> App Store: [Fewshot: AI Photo Sorter](https://apps.apple.com/app/fewshot-ai-photo-sorter/id6824167683)

사진 자동 분류 앱 — 동작 방식 및 필수 기능
0. 기본적으로 사진 갤러리 앱이다.
1. 틴더처럼, 내 아이폰 갤러리에 있는 사진을 위로 한장씩 넘기면서 본다.
2. 한장한장 넘길 때마다, 미리 지정해 놓은 클래스로 분류한다. (클래스는 여러개일 수 있으니 이 부분이 틴더랑 다름)
3. 각 클래스마다 몇개의 샘플이 채워지고 나면 그 뒤로는 사진이나 동영상마다 임베딩을 만들어, 그 임베딩과 라벨링된 클래스를 활용해 새 이미지의 클래스를 자동 분류한다.
4. 임베딩 모델은 google/embeddinggemma-2 을 허깅페이스에서 가져다 쓴다.
5. 자동분류된 사진을 다시 틴더처럼 올리면서 검수한다.
6. 점점 많은 샘플을 분류하면 분류 정확도가 더 정확해진다.
7. 사진을 올리다가 중간에 광고가 뜨게 만든다.
8. 광고는 자체 소싱이 아니라 다른 플랫폼, ex 구글 애드센스 같은 것이 등장하게 한다.
9. 한번 결제하면, 혹은 구독하면, 광고 안뜨고 사용할 수 있게 만들고 싶은데, 적절한 수익 모델을 만들 아이디어가 필요하다.
10. 일단은 ios 앱만 만든다.

---

# 구현 노트

## 실행
1. `Fewshot.xcodeproj`를 Xcode 26 이상으로 연다. 패키지(AdMob, UMP, LiteRT-LM)는 자동으로 받아진다.
2. `Fewshot` 스킴으로 실행한다. 인앱 결제는 `Config/Fewshot.storekit`로 로컬 테스트된다.
3. 앱 이름, 번들 ID, AdMob ID는 **`Config/App.xcconfig` 한 곳**에서 바꾼다. 지금은 Google 테스트 광고 ID가 들어 있다.

## 동작
| 화면 | 동작 |
|---|---|
| 분류 | 사진/동영상을 한 장씩 본다. 칩 탭 = 분류 후 다음 장, 위로 스와이프 = 건너뛰기, ↶ = 되돌리기, 📅 = 날짜로 이동, "N장 분류됨" = 분류한 사진 보기·고치기 |
| 검수 | AI 예측은 플랜과 상관없이 검토 없이 바로 클래스로 들어간다. 검수 탭에는 갤러리에서 분류 탭으로 되돌린 사진만 AI 예측과 함께 나온다. 예측한 칩이 강조되고, 위로 스와이프 = 승인, 다른 칩 탭 = 수정 |
| 카메라 | 클래스를 고르면 기본 카메라가 열린다. 찍은 사진·동영상은 보관함에 저장되면서 그 클래스로 바로 분류된다. 저장 후 카메라가 다시 열려 계속 찍을 수 있다 |
| 갤러리 | 전체 / 분류된 사진 / 클래스별 / 검수 대기 / 건너뜀. 핀치로 한 줄 1~7장. 사진을 누르면 전체 화면으로 열려 좌우로 넘겨 보고, 아래로 쓸어 닫고, 한 번 눌러 막대를 숨기고, 아래 칩으로 분류를 바꾼다 (`PhotoViewer`). "선택"으로 여러 장(또는 모두)을 골라 한 클래스로 분류하거나, 분류 탭으로 되돌리거나, iOS 공유 시트로 보낸다 |
| 설정 | 튜토리얼 다시 보기, 클래스 관리, 자동 분류 기준(클래스당 샘플 수), 엄격도, AI 모델, 앨범 동기화, Pro |

- **임베딩**: `google/embeddinggemma-2`의 Google 공식 LiteRT 변환본(텍스트+비전 440M, int4, 388MB)을 처음 한 번 내려받아 **기기 안에서** 실행한다. 사진은 기기 밖으로 나가지 않는다. 동영상은 최대 4프레임을 한 입력으로 넣는다.
- **분류기**: 클래스별로 가장 비슷한 샘플 5개의 코사인 유사도 평균 → softmax 신뢰도. 신뢰도가 기준(느슨 0.5 / 보통 0.65 / 엄격 0.8) 이상이면 검토 없이 클래스로 확정하고(`.auto`, 학습 샘플로는 쓰지 않는다), 아니면 분류 덱에 남는다. 무료 플랜은 하루 한도만큼 신뢰도 높은 순으로 확정하고 넘친 예측은 지워 분류 덱에 돌려놓는다. 임베딩은 남아 있어 다음 날 다시 예측한다. 라벨이 5개 쌓일 때마다 예측을 다시 계산해서 분류할수록 정확해진다.
- **사진 앱 연동**: 클래스마다 같은 이름의 앨범을 만들고 분류 결과를 넣는다. 원본은 옮기거나 지우지 않는다.
- **튜토리얼**: 처음 켜면 실제 화면을 비추며 8단계로 안내한다 (`Fewshot/Features/Tutorial`). 설정에서 다시 볼 수 있다.
- **디자인**: 흑백 '측정 기기' 톤. 색·글꼴·버튼·눈금자는 `Fewshot/Shared/Theme.swift` 한 곳에 있다.
- **다국어**: 영어(기본) + App Store가 지원하는 34개 언어. `Fewshot/Localizable.xcstrings`, `Fewshot/InfoPlist.xcstrings`.

## 수익 모델 (README 9번 제안)
| | 무료 | Pro |
|---|---|---|
| 광고 | 사진 12장마다 네이티브 광고 카드 (AdMob). 자동 분류 한도를 다 쓰면 '광고 보고 20장 더 분류' 버튼 (보상형, 사용자가 눌렀을 때만, 하루 횟수 제한 없음) | 없음 |
| 클래스 | 최대 4개 | 무제한 |
| 자동 분류 | AI가 처음 자동 분류한 날은 100장, 다음 날부터 하루 10장까지 검토 없이 바로 클래스로 (`AppConfig.Free.firstDayAutoSortLimit`, `dailyAutoSortLimit`). 기기 시간 자정에 다시 채워지고, 앱을 열면 이어서 분류한다. AI가 확정한 사진을 사용자가 다른 클래스로 고치면 그 장수는 한도에서 빠진다 | 모든 사진을 한 번에 + 충전 중 백그라운드 분류 |

- Pro 상품: 월 ₩2,900 / 연 ₩19,000 (7일 무료 체험) / **평생 ₩39,000** (가격은 App Store Connect에서 조정)
- 모델이 기기에서 돌아 **서버 비용이 0원**이므로 평생 이용권을 팔아도 손해가 없다. 구독을 꺼리는 사용자는 평생권으로, 가볍게 써 보려는 사용자는 월간으로 받는다.
- 광고 동의(UMP)와 추적 허용(ATT)은 첫 실행 튜토리얼이 끝나면(완료 또는 건너뛰기) 사진 권한과 상관없이 묻는다. 예전에는 사진을 3장 분류한 뒤에 물었는데, 사진 권한을 거부한 심사자가 ATT 요청을 찾지 못해 반려됐다(2026-10-30 심사).

## 테스트
```bash
# 단위 + UI 테스트
xcodebuild test -scheme Fewshot -destination 'platform=iOS Simulator,name=iPhone 17 Pro'

# 실제 모델 few-shot 정확도 (모델 파일과 클래스별 사진 폴더 필요)
TEST_RUNNER_FEWSHOT_MODEL_PATH=/path/embeddinggemma-2-text-vision-440m.litertlm \
TEST_RUNNER_FEWSHOT_SAMPLES_DIR=/path/samples \
xcodebuild test -scheme Fewshot -destination '...' -only-testing:FewshotTests/EmbeddingIntegrationTests
```

## 출시
앱 이름은 **Fewshot: AI Photo Sorter** (번들 ID `com.minhyeong.albumate`). 출시 자료와 순서는 [release/README.md](release/README.md)에 있다.

```bash
scripts/release_preflight.sh --archive   # 출시 전 점검 + Release 아카이브
scripts/publish_site.sh                  # 공개 페이지 게시 (goyo-drive.github.io/fewshot/)
FEWSHOT_MODEL_PATH=… scripts/screenshots.sh   # 35개 언어 스토어 스크린샷
```

- AdMob: 개발(Debug) 빌드는 Google 테스트 ID, 출시(Release) 빌드는 `Config/App.xcconfig`의 실제 ID를 쓴다.
- 남은 수동 작업: App Store Connect 앱 등록·계약·인앱 결제 상품, AdMob 개인정보 메시지, 빌드 업로드와 심사 제출.
