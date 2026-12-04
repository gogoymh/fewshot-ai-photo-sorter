# 인앱 결제 상품 등록 (App Store Connect)

App Store Connect › 앱 › 수익화 › 인앱 구입 / 구독에서 만든다. **상품 ID는 코드(`AppConfig.Products`)와 `Config/Fewshot.storekit`과 정확히 같아야 한다.**
설명은 45자, 표시 이름은 30자 제한. 첫 버전은 상품을 **앱 버전과 함께 심사 제출**해야 한다.

## 구독 그룹
| 항목 | 값 |
| --- | --- |
| 참조 이름 | Fewshot Pro |
| 그룹 표시 이름 (en-US / ko) | Fewshot Pro / Fewshot Pro |

## 상품
| 참조 이름 | 상품 ID | 종류 | 기간 | 가격 (대한민국) | 소개 혜택 |
| --- | --- | --- | --- | --- | --- |
| Pro Monthly | `com.minhyeong.albumate.pro.monthly` | 자동 갱신 구독 (그룹 Fewshot Pro) | 1개월 | ₩2,900 | 없음 |
| Pro Yearly | `com.minhyeong.albumate.pro.yearly` | 자동 갱신 구독 (그룹 Fewshot Pro) | 1년 | ₩19,000 | 무료 체험 1주 (신규 구독자) |
| Pro Lifetime | `com.minhyeong.albumate.pro.lifetime` | 비소모품 | — | ₩39,000 | — |

- 가격은 대한민국을 기준 가격으로 정하면 다른 나라는 App Store가 환율에 맞춰 정한다.
- **판매하지 않는 나라(중국)에도 구독 가격은 있어야 한다.** 없으면 구독이 "메타데이터 누락"으로 남고 웹에는 "구독 가격을 추가해야 합니다"만 뜬다. 정확한 원인은 API `POST /v1/subscriptionSubmissions`의 409 응답에 나온다("missing pricing for the following territories: (CHN)"). 판매 지역에서 빼는 것은 사용 가능 여부(availability)로 한다.
- 구독 그룹 안 순위: Yearly(1) → Monthly(2). 같은 그룹이라 서로 업그레이드·다운그레이드된다.

## 현지화 (표시 이름 / 설명)
35개 언어 전체: [iap-localizations.json](iap-localizations.json) (App Store Connect API로 입력함). 아래는 영어·한국어.
| 상품 | en-US | ko |
| --- | --- | --- |
| Monthly | Fewshot Pro Monthly / No ads, unlimited classes and sorting. | Fewshot Pro 월간 / 광고 없이 클래스와 자동 분류 무제한 |
| Yearly | Fewshot Pro Yearly / Pro for a year, starting with a 7-day trial. | Fewshot Pro 연간 / 7일 무료 체험 후 1년 이용 |
| Lifetime | Fewshot Pro Lifetime / Pay once and keep Pro forever. | Fewshot Pro 평생 / 한 번 결제로 Pro를 계속 사용 |

## 심사 정보 (상품마다)
- **스크린샷:** 상품마다 그 요금제를 고른 영어 Pro 화면(요금제·가격·자동 갱신 고지·버튼 문구가 보이게: 연간 "Start 7-day free trial", 월간 "Get Pro for $1.99", 평생 "Get Pro for $22.99"). 구독하지 않은 시뮬레이터에서 샌드박스 상품을 불러와 찍는다. 투명도(알파) 채널이 있으면 "IMAGE_INCORRECT_DIMENSIONS"로 거절되므로 RGB로 저장한다.
- **메모:** Pro unlocks unlimited classes, sorting the whole library at once, background sorting while charging, and removes the native ads shown every 12 photos. Purchase from Settings > Upgrade to Pro. Restore Purchases is in Settings and on the Pro screen.
