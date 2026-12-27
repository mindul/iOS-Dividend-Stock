# 배당강아지

국내 배당주의 예상 배당금과 일정을 관리하고, 조건에 맞는 배당주를 찾는 개인용 iPhone 앱입니다.
한국투자증권 Open API는 **조회에만** 씁니다. 주문·계좌·잔고 기능은 없습니다.

## 실행

Xcode 27과 [XcodeGen](https://github.com/yonaskolb/XcodeGen)(`brew install xcodegen`)이 필요합니다.

```sh
xcodegen generate
open DividendApp.xcodeproj
```

### iPhone에 설치

1. Xcode의 Settings → Accounts에 Apple 계정을 추가합니다.
2. `DividendApp` 타깃의 Signing & Capabilities에서 Team을 고릅니다.
3. iPhone을 연결하고 실행합니다. 처음에는 iPhone의 개발자 모드를 켜고 개발자 인증서를 신뢰해야 합니다.

무료 Apple 계정으로 설치한 앱은 7일 뒤 열리지 않습니다. 다시 실행해 설치하면 기록은 그대로 남습니다.
만료 전날부터는 앱을 실행할 때 다시 설치하라는 알림이 뜹니다.
**앱을 지우면 기록도 사라지므로** 설정 → 백업에서 가끔 내보내 두세요.

### API 키

앱의 설정 탭에 App Key와 App Secret을 한 번 입력합니다. Keychain에만 저장되며 `.env`는 앱에 들어가지 않습니다.

## 테스트

```sh
swift test --package-path Packages/DividendCore
xcodebuild test -project DividendApp.xcodeproj -scheme DividendApp -destination 'platform=iOS Simulator,name=iPhone 17'
```

테스트는 실제 API를 부르지 않습니다. 화면 테스트는 `-demo` 인자로 예시 데이터를 씁니다(DEBUG 빌드 전용).

## 매년 할 일

`Packages/DividendCore/Sources/DividendCore/Resources/krx-holidays.json`에 다음 해 휴장일을 추가합니다. 현재 2027년까지 있습니다.
목록이 없는 해에는 마지막 매수일에 "휴장일 미반영"이 표시됩니다. 임시공휴일이 새로 생기면 그해 목록도 고쳐야 합니다.

## 구조

| 위치 | 내용 |
|---|---|
| `Packages/DividendCore/Sources/DividendCore` | 계산과 데이터 공급자(KIS API, 종목 파일) |
| `Packages/DividendCore/Sources/DividendStore` | 저장, 갱신, 화면 상태 |
| `DividendApp` | SwiftUI 화면, 알림 |

데이터 출처를 바꾸려면 `StockDirectory`, `QuoteProvider`, `DividendProvider`를 새로 구현합니다.

## 계산 기준

- **배당수익률**: 최근 1년간 지급된 배당 ÷ 가격. 평소보다 크게 튄 배당은 평소 수준으로 낮춰 계산하고 표시합니다.
- **PER, PBR**: 가격 ÷ API의 EPS, BPS. **ROE**: 종목 파일의 값.
- 우선주의 ROE, PER, PBR은 보통주 실적으로 계산합니다.
- 추천 화면은 종목 파일의 기준가를, 보유·관심 화면은 현재가를 씁니다.

### 실제 데이터 확인 (2026-12-26)

앱과 같은 코드로 전 종목을 받는 데 6분 51초가 걸렸고 실패한 종목은 없었습니다. 대상 2,655종목 중 최근 1년 배당 종목은 1,364개입니다.

| 종목 | 기준가 | ROE | PER | PBR | 배당수익률 |
|---|---|---|---|---|---|
| KT&G | 162,600 | 12.1% | 18.1 | 1.81 | 4.0% |
| 기업은행 | 18,710 | 7.2% | 5.5 | 0.40 | 6.7% |
| SK텔레콤 | 73,500 | 9.7% | 38.6 | 1.21 | 3.3% |
| 삼성전자 | 180,800 | 42.2% | 27.5 | 2.82 | 0.9% |
| JYP Ent. | 47,100 | 17.0% | 10.4 | 2.51 | 1.8% |

### 네이버 증권과 비교 (2026-12-27)

앱의 값은 위 표와 같고, 네이버의 값은 2026-12-24 종가와 2026년 9월 기준 실적입니다.

| 종목 | 가격 (앱 / 네이버) | PER | PBR | 배당수익률 |
|---|---|---|---|---|
| KT&G | 162,600 / 159,500 | 18.1 / 15.80 | 1.81 / 1.76 | 4.0% / 4.06% |
| 기업은행 | 18,710 / 18,860 | 5.5 / 5.65 | 0.40 / 0.40 | 6.7% / 6.72% |
| SK텔레콤 | 73,500 / 76,000 | 38.6 / 12.38 | 1.21 / 1.05 | 3.3% / 값 없음 |
| 삼성전자 | 180,800 / 183,900 | 27.5 / 5.78 | 2.82 / 1.98 | 0.9% / 3.27% |
| JYP Ent. | 47,100 / 47,150 | 10.4 / 15.81 | 2.51 / 2.35 | 1.8% / 1.86% |

- **가격**: 종목 파일의 기준가는 네이버의 "전일" 가격과 같습니다. 최신 종가보다 한 거래일 늦습니다.
- **PER, PBR**: 앱은 시세 API의 EPS·BPS를 쓰며, 이 값은 2025년 연간 실적입니다. 실적이 크게 변한 종목은 네이버와 많이 다릅니다.
- **배당수익률**: 삼성전자는 앱이 일시적으로 큰 배당을 평소 수준으로 낮춰 계산해 다릅니다.
- **ROE**: 네이버에 같은 기준의 값이 없어 비교하지 않았습니다. 앱의 ROE는 2026년 9월 기준이라 PER·PBR과 실적 시점이 다릅니다.

**남은 일**: PER·PBR을 최근 분기까지의 실적으로 바꿉니다. KIS의 재무비율 API(`finance/financial-ratio`)를 쓸 계획이지만
2026-12-27(일)에는 404로 응답하지 않아, 분기 EPS가 누적값인지 확인하지 못했습니다.
