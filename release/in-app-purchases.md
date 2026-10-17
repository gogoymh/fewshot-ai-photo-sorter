# 인앱 결제 상품 등록 (App Store Connect)

App Store Connect › 앱 › 수익화 › 인앱 구입 / 구독에서 만든다. **상품 ID는 코드(`AppConfig.Products`)와 `Config/Hanna.storekit`과 정확히 같아야 한다.**
설명은 45자, 표시 이름은 30자 제한. 첫 버전은 상품을 **앱 버전과 함께 심사 제출**해야 한다.

## 구독 그룹
| 항목 | 값 |
| --- | --- |
| 참조 이름 | Albumate Pro |
| 그룹 표시 이름 (en-US / ko) | Albumate Pro / Albumate Pro |

## 상품
| 참조 이름 | 상품 ID | 종류 | 기간 | 가격 (대한민국) | 소개 혜택 |
| --- | --- | --- | --- | --- | --- |
| Pro Monthly | `com.minhyeong.albumate.pro.monthly` | 자동 갱신 구독 (그룹 Albumate Pro) | 1개월 | ₩2,900 | 없음 |
| Pro Yearly | `com.minhyeong.albumate.pro.yearly` | 자동 갱신 구독 (그룹 Albumate Pro) | 1년 | ₩19,000 | 무료 체험 1주 (신규 구독자) |
| Pro Lifetime | `com.minhyeong.albumate.pro.lifetime` | 비소모품 | — | ₩39,000 | — |

- 가격은 대한민국을 기준 가격으로 정하면 다른 나라는 App Store가 환율에 맞춰 정한다.
- 구독 그룹 안 순위: Yearly(1) → Monthly(2). 같은 그룹이라 서로 업그레이드·다운그레이드된다.

## 현지화 (표시 이름 / 설명)
| 상품 | en-US | ko |
| --- | --- | --- |
| Monthly | Albumate Pro Monthly / No ads, unlimited classes and sorting. | Albumate Pro 월간 / 광고 없이 클래스와 자동 분류 무제한 |
| Yearly | Albumate Pro Yearly / Pro for a year, starting with a 7-day trial. | Albumate Pro 연간 / 7일 무료 체험 후 1년 이용 |
| Lifetime | Albumate Pro Lifetime / Pay once and keep Pro forever. | Albumate Pro 평생 / 한 번 결제로 Pro를 계속 사용 |

## 심사 정보 (상품마다)
- **스크린샷:** Pro 화면(설정 › Pro로 업그레이드). Xcode에서 ▶로 실행하면 `Config/Hanna.storekit`으로 상품이 표시되므로 그 화면을 캡처한다. (명령줄로 설치한 빌드는 상품을 불러오지 못한다.)
- **메모:** Pro unlocks unlimited classes, sorting the whole library at once, background sorting while charging, and removes the native ads shown every 12 photos. Purchase from Settings > Upgrade to Pro. Restore Purchases is in Settings and on the Pro screen.
