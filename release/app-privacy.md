# App Store 개인정보 라벨 답안

App Store Connect › 앱 개인정보에 입력할 내용. 개발자는 서버·분석 도구가 없어 직접 수집하는 데이터가 없다.
수집 항목은 무료 버전의 **Google Mobile Ads SDK(AdMob)** 몫이다. 입력 전에 Google의 최신 안내와 대조한다:
<https://developers.google.com/admob/ios/privacy/data-disclosure>

## 수집하지 않는 것 (근거)
| 데이터 | 이유 |
| --- | --- |
| 사진·동영상 | 기기 안에서만 처리, 전송하지 않음 (App Store 기준 "수집" 아님) |
| 분류 기록·임베딩·설정 | 기기 안 SwiftData·UserDefaults에만 저장 |
| 구매 내역 | Apple(StoreKit)이 처리, 개발자는 기기에서 권한 여부만 확인 |
| 모델 다운로드 | Hugging Face가 IP를 보지만 요청을 처리하는 데만 쓰이고 개발자가 받지 않음 |

## 수집하는 것 (AdMob)
"데이터를 수집합니까?" → **예**

| 데이터 유형 | 용도 | 사용자와 연결 | 추적 |
| --- | --- | --- | --- |
| 위치 › 대략적인 위치 (IP 기반) | 제3자 광고, 분석 | 아니요 | 예 |
| 식별자 › 기기 ID (IDFA·IDFV) | 제3자 광고, 분석 | 아니요 | 예 |
| 사용 데이터 › 제품 상호 작용 | 제3자 광고, 분석 | 아니요 | 예 |
| 사용 데이터 › 광고 데이터 | 제3자 광고, 분석 | 아니요 | 예 |
| 진단 › 충돌 데이터, 성능 데이터, 기타 진단 데이터 | 제3자 광고, 분석 | 아니요 | 아니요 |

- 추적: 앱은 ATT 허용을 받은 뒤에만 광고 식별자를 쓴다. 허용하지 않은 사용자에게도 위 데이터 일부는 광고 제공·측정에 쓰이므로 항목은 그대로 둔다.
- Pro 사용자는 광고 SDK가 시작되지 않는다(`AdManager.startIfNeeded`). 라벨은 앱 단위라 그대로 둔다.

## 개인정보 매니페스트
- 앱: `Fewshot/PrivacyInfo.xcprivacy` — 추적 안 함, UserDefaults(CA92.1)·파일 시각(C617.1) 사용 사유.
- Google Mobile Ads·UMP SDK는 자체 매니페스트를 포함하고, 아카이브 시 Xcode가 합친다 (Organizer › Generate Privacy Report로 확인).
