# 배당강아지

국내 배당주의 예상 배당금과 일정을 관리하고, 조건에 맞는 배당주를 찾는 개인용 iPhone 앱입니다.
한국투자증권 Open API는 **조회에만** 씁니다. 주문·계좌·잔고 기능은 없습니다.

## 화면

| 탭 | 내용 |
|---|---|
| 배당 | 보유 종목의 앞으로 1년 예상 배당금(세후)과 일정, 지난 1년간 받은 배당금 |
| 보유 | 매수·매도 기록, 평가손익, 매입가 대비 배당수익률 |
| 관심 | 관심 종목의 시세와 지표, 메모, 목표 매수가, 추천 조건 충족 여부 |
| 추천 | ROE, PER, PBR, 배당수익률, 시가총액 조건으로 배당주 검색 |
| 설정 | API 키, 배당소득세율, 배당 일정 알림, 백업 |

## 실행

Xcode 27과 [XcodeGen](https://github.com/yonaskolb/XcodeGen)(`brew install xcodegen`)이 필요합니다. 앱은 iOS 26 이상에서 동작합니다.

```sh
xcodegen generate
open DividendApp.xcodeproj
```

`DividendApp.xcodeproj`는 `project.yml`에서 만들어지며 저장소에 넣지 않습니다. 설정은 `project.yml`에서 고칩니다.
API 키 없이 둘러보려면 Xcode의 실행 인자에 `-demo`를 넣습니다. 예시 데이터가 나옵니다(DEBUG 빌드 전용).

### iPhone에 설치

1. Xcode의 Settings → Accounts에 Apple 계정을 추가합니다.
2. 다른 계정으로 설치한다면 `project.yml`의 `DEVELOPMENT_TEAM`을 자신의 Team ID로 바꾸고 `xcodegen generate`를 다시 실행합니다.
3. iPhone을 연결하고 실행합니다. 처음에는 iPhone의 개발자 모드를 켜고 개발자 인증서를 신뢰해야 합니다.

무료 Apple 계정으로 설치한 앱은 7일 뒤 열리지 않습니다. 앱을 지우지 않고 다시 설치하면 기록은 그대로 남습니다.
만료 전날부터는 앱을 실행할 때 다시 설치하라는 안내가 뜹니다. 설정에서 배당 일정 알림을 켜면 전날 오전 9시에 iPhone 알림도 옵니다.
**앱을 지우면 기록도 사라지므로** 설정 → 백업에서 가끔 내보내 두세요. 백업 파일에 API 키는 들어가지 않습니다.

### API 키

앱의 설정 탭에 입력합니다. 키는 iPhone의 Keychain에만 저장하며, 앱은 `.env`를 읽지 않습니다.

| 키 | 필요 여부 | 용도 |
|---|---|---|
| 한국투자증권 App Key, App Secret | 필수 | 시세, 배당 일정 |
| [OpenDART](https://opendart.fss.or.kr) 인증키 | 선택 | 최근 1년 실적으로 ROE·PER·PBR 계산 |

### 추천 데이터 받기

추천 탭에서 처음 조회하면 전 종목 데이터를 받습니다. 배당과 증권사 실적에 약 7분, DART 키를 넣으면 DART 실적에 약 5분이 더 걸립니다.
받는 동안 앱을 열어 두어야 하며, 중간에 멈춰도 "이어서 받기"로 남은 종목부터 받습니다.

- 배당과 증권사 실적은 받은 지 7일이 지나면 다시 받을 수 있습니다.
- DART 실적은 다음 정기보고서가 나올 때까지 다시 받지 않습니다.

## 테스트

```sh
swift test --package-path Packages/DividendCore
xcodebuild test -project DividendApp.xcodeproj -scheme DividendApp -destination 'platform=iOS Simulator,name=iPhone 17'
```

테스트는 실제 API를 부르지 않고 예시 데이터를 씁니다. **서버 접속 문제는 테스트로 잡히지 않으므로**, 통신 코드를 고치면 앱에서 직접 확인해야 합니다.

## 매년 할 일

`Packages/DividendCore/Sources/DividendCore/Resources/krx-holidays.json`의 `holidays`에 다음 해 휴장일을, `coveredYears`에 그 연도를 추가합니다. 현재 2027년까지 있습니다.
목록이 없는 해에는 마지막 매수일에 "휴장일 미반영"이 표시됩니다. 임시공휴일이 새로 생기면 그해 목록도 고쳐야 합니다.

## 구조

| 위치 | 내용 |
|---|---|
| `Packages/DividendCore/Sources/DividendCore` | 계산과 데이터 공급자(KIS API, DART API, 종목 파일) |
| `Packages/DividendCore/Sources/DividendStore` | 저장, 갱신, 화면 상태 |
| `DividendApp` | SwiftUI 화면, 알림 |
| `DividendAppTests`, `DividendAppUITests` | Keychain 테스트, 화면 테스트 |
| `docs/superpowers/specs` | 설계 문서 |

데이터 출처를 바꾸려면 `StockDirectory`, `QuoteProvider`, `DividendProvider`, `FinancialsProvider`를 새로 구현합니다.

## 계산 기준

- **배당수익률**: 최근 1년간 지급된 배당 ÷ 가격. 같은 종류의 직전 배당(최대 4회) 중앙값의 2배를 넘는 배당은 중앙값으로 낮춰 계산합니다.
- **분기배당 전환**: 결산배당만 하던 회사가 분기배당을 시작하면(예: 광주신세계) 1년 총액은 그대로라고 봅니다. 예전 결산배당에서 분기로 나눠 준 금액을 빼되, 분기배당 한 번보다 작게 낮추지는 않습니다. 예상 배당금에도 같은 기준을 씁니다.
- **액면분할·병합**: 배당 당시와 지금의 액면가를 비교해 예전 배당금을 지금 주식 수에 맞춥니다. 거래 기록은 자동으로 바꾸지 않고, 고쳐야 할 때 보유 종목 화면에서 방법을 알려 줍니다.
- **ROE, PER, PBR**: DART 정기보고서의 최근 1년(4개 분기) 지배주주 순이익과 자본으로 계산합니다. PER·PBR의 시가총액에는 우선주를 더합니다.
  - DART 키가 없거나, 12월 결산이 아니거나, 지배주주 몫을 구분할 수 없는 회사는 증권사 값(시세 API의 EPS·BPS, 종목 파일의 ROE)을 씁니다. 증권사의 EPS·BPS는 직전 연간 실적이라 최근 실적과 차이가 클 수 있습니다.
  - 우선주는 보통주 실적으로 계산합니다.
- **가격**: 추천 목록은 종목 파일의 기준가(전 거래일 종가)를, 종목 상세와 보유·관심 화면은 현재가를 씁니다.

### 알려진 한계

- 무상증자, 주식배당, 무액면 주식의 분할은 배당금에 반영하지 않습니다. 주식 수는 그대로 두고 액면가만 낮춘 감자는 액면분할로 잘못 볼 수 있습니다.
- 분기배당 전환은 중간배당이 두 번 이상 발표돼야 알 수 있습니다. 그 전에는 배당수익률과 예상 배당금이 실제보다 높게 나올 수 있습니다.
- 일시적으로 큰 배당을 낮춰 계산하므로 다른 서비스보다 배당수익률이 낮게 나올 수 있습니다(예: 삼성전자).

### DART

- 여러 회사를 한 번에 받는 `fnlttMultiAcnt`는 지배주주 몫을 구분하지 않아 LG의 PER이 17.29로 틀어집니다. 그래서 `fnlttSinglAcntAll`로 회사마다 받습니다.
- DART 서버는 순방향 비밀성(forward secrecy)을 지원하지 않아 iOS가 기본 설정에서 접속을 막습니다. `Info.plist`에서 `opendart.fss.or.kr`에만 이 조건을 뺐습니다. 암호화와 인증서 확인은 그대로입니다.

같은 계산식으로 2026년 9월 기준 값을 구해 네이버 증권과 비교한 결과입니다(2026-12-27, DART / 네이버).

| 종목 | ROE (%) | PER | PBR |
|---|---|---|---|
| 광주신세계 | 5.89 / 5.89 | 5.38 / 5.49 | 0.31 / 0.31 |
| 삼성전자 | 42.26 / 42.26 | 5.55 / 5.78 | 1.95 / 1.98 |
| KT&G | 12.13 / 12.13 | 15.03 / 15.80 | 1.80 / 1.76 |
| LG | 2.28 / 2.28 | 25.11 / 26.00 | 0.56 / 0.57 |
| 기업은행 | 7.28 / 7.28 | 5.60 / 5.65 | 0.40 / 0.40 |
