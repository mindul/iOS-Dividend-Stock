# 국내 배당주 관리 앱 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 보유 배당주의 예상 배당금과 일정을 관리하고, 직접 입력한 조건으로 전체 시장의 배당주를 조회해 관심종목으로 관리하는 개인용 iOS 앱을 만든다.

**Architecture:** 계산, 파일 해석, API 통신은 로컬 Swift 패키지 `DividendCore`에 두고 macOS에서 `swift test`로 빠르게 검증한다. 앱 타깃 `DividendApp`은 SwiftData 저장과 SwiftUI 화면만 맡는다. 데이터 출처는 프로토콜 뒤에 두어 교체할 수 있게 한다.

**Tech Stack:** Swift 6.2 이상, SwiftUI, SwiftData, Swift Charts, URLSession, Compression, Security, Swift Testing. 프로젝트 파일 생성에만 XcodeGen 사용.

**Spec:** `docs/superpowers/specs/2026-12-26-dividend-app-design.md`

## Global Constraints

- 최소 iOS 26. 앱에 외부 라이브러리를 넣지 않는다.
- 조회 전용: 주문·계좌·잔고 API 경로(`/trading/`)를 코드에 넣지 않는다.
- `.env`를 읽거나 앱·커밋에 포함하지 않는다. 키와 토큰은 Keychain에만 저장하고 로그, 오류 문구, 내보내기 파일에 남기지 않는다.
- 테스트에서 실전 API를 호출하지 않는다.
- 금액과 비율은 `Decimal`, 종목코드는 `String`으로 다룬다. 날짜는 한국 시간(`Asia/Seoul`) 기준이다.
- 세율 기본값 15.4%, 세후 금액은 원 미만 버림.
- 동시 요청 최대 4개, 초당 10건 이하.
- 추정·미정 값을 확정처럼 보여주지 않는다. 상태는 색과 함께 글자나 기호로 표시한다.
- 화면 문구는 한국어. 오름은 빨강, 내림은 파랑.
- 앱 표시 이름은 `배당다람쥐`, 번들 ID는 `local.dividendsquirrel.app`.

## 설계서를 구체화한 결정

1. "최근 365일 배당"은 **지급일 기준**이다(지급일이 없으면 기준일). 기준일로 세면 1~3월에 결산배당이 빠져 수익률과 예상액이 갑자기 줄어든다.
2. 금액이 0인 "미정" 배당은 일정에 "금액 미정"으로 보여주지만 **알림은 보내지 않는다**. KT&G처럼 기준일 자체가 바뀔 수 있기 때문이다.
3. 추천 대상 구분 코드는 `ST`(주식), `RT`(리츠), `IF`(인프라펀드), `FS`(외국주식), `DR`(예탁증권)이다. 2026-12-26 파일 기준 거래정지 제외 전 2,775종목이다.
4. 조건 하나라도 미충족이면 "미충족", 미충족은 없지만 값이 없는 조건이 있으면 "판정 불가"다.

## Review Focus

1. 매도 기록이 있는 종목의 매수 기록을 나중에 수정·삭제하면 → 보유 수량이 음수가 되는 변경은 막고 이유를 보여준다. (Task 2, 7, 8)
2. 전 종목 수집 중 앱을 나갔다 오면 → 처음부터가 아니라 남은 종목부터 이어서 받는다. (Task 7)
3. API 키를 붙여넣을 때 앞뒤 공백이나 줄바꿈이 섞이면 → 제거하고 저장한다. (Task 6)
4. 보유·관심종목이 상장폐지되어 종목 파일에서 사라지면 → 기록을 지우지 않고 "시세 없음"으로 표시한다. (Task 7)
5. 종목 파일이 잘리거나 형식이 바뀌면 → 기존 데이터를 유지하고 오류를 표시한다. (Task 5, 7)

## File Structure

```
project.yml                         XcodeGen 설정
Packages/DividendCore/
  Sources/DividendCore/
    DayDate.swift  TradingCalendar.swift  Resources/krx-holidays.json
    Position.swift
    Dividend.swift  DividendAnalyzer.swift  DividendForecaster.swift
    Criteria.swift  Metrics.swift
    ZipReader.swift  MasterFileParser.swift
    Providers.swift  HTTPTransport.swift  RateLimiter.swift
    SecretStore.swift  KISTokenProvider.swift  KISClient.swift  KRXStockDirectory.swift
    NotificationPlanner.swift  Backup.swift
  Tests/DividendCoreTests/          소스 파일별 테스트, Fixtures/
DividendApp/
  App/  Persistence/  Services/  Features/{Dividend,Holdings,Recommend,Watch,Settings}/  Assets.xcassets
DividendAppTests/
```

## 사전 준비

- [ ] Xcode 27 설치(iOS 플랫폼만), 실행 후 `sudo xcode-select -s /Applications/Xcode.app` (사용자가 직접 실행)
- [ ] `brew install xcodegen`
- [ ] 확인: `xcodebuild -version`이 27 이상, `xcrun simctl list devices available`에 iPhone이 1개 이상. 아래 `$SIM`은 그중 하나의 이름이다.

명령 약칭:
- **CORE** = `swift test --package-path Packages/DividendCore`
- **APP** = `xcodebuild test -project DividendApp.xcodeproj -scheme DividendApp -destination "platform=iOS Simulator,name=$SIM" -derivedDataPath .build/dd -quiet`

---

### Task 1: 프로젝트 뼈대, 날짜, 거래일

**Files:**
- Create: `.gitignore`, `project.yml`, `Packages/DividendCore/Package.swift`, `DayDate.swift`, `TradingCalendar.swift`, `Resources/krx-holidays.json`, `DividendApp/App/DividendApp.swift`, `DividendApp/Assets.xcassets`
- Test: `DayDateTests.swift`, `TradingCalendarTests.swift`

**Interfaces:**
- Produces:
  - `struct DayDate: Hashable, Comparable, Codable, Sendable { let year, month, day: Int; init?(year:month:day:); init?(parsing: String); static func today(now: Date) -> DayDate; func adding(days: Int) -> DayDate; func addingYears(_: Int) -> DayDate; func days(to: DayDate) -> Int; func date(hour: Int) -> Date; var compact: String }`
  - `struct TradingCalendar: Sendable { init(holidays: Set<DayDate>, coveredYears: Set<Int>); static func bundled() throws -> TradingCalendar; func isTradingDay(_: DayDate) -> Bool; func lastBuyDate(recordDate: DayDate) -> DayDate; func exDate(recordDate: DayDate) -> DayDate; func isApproximate(_: DayDate) -> Bool }`

- [ ] **Step 1: 저장소 준비.** `.gitignore`에 `.env`, `.build/`, `DerivedData/`, `*.xcodeproj`, `xcuserdata/`, `.DS_Store`를 넣은 뒤 `git init`. `git check-ignore .env`가 `.env`를 출력해야 다음으로 진행한다.
- [ ] **Step 2: 뼈대 생성.** 패키지는 iOS 26·macOS 26, 라이브러리 `DividendCore`, `resources: [.process("Resources")]`, 테스트 타깃은 `[.copy("Fixtures")]`. `project.yml`에는 앱 `DividendApp`, 단위 테스트 `DividendAppTests`, 로컬 패키지 의존성, 표시 이름과 번들 ID를 넣는다. 앱은 빈 `TabView`로 시작한다.
- [ ] **Step 3: 아이콘 등록.** `docs/superpowers/specs/assets/app-icon.png`를 투명 채널 없는 1024×1024 PNG로 변환해 `AppIcon`에 넣는다. `sips -g hasAlpha` 결과가 `no`여야 한다.
- [ ] **Step 4: 실패하는 테스트 작성**

```swift
@Test func parsesBothKISFormats() {
    #expect(DayDate(parsing: "20260821") == DayDate(year: 2026, month: 8, day: 21))
    #expect(DayDate(parsing: "2026/09/07") == DayDate(year: 2026, month: 9, day: 7))
    #expect(DayDate(parsing: "") == nil)
    #expect(DayDate(parsing: "20260231") == nil)
}
@Test func leapDayMovesToFeb28() {
    #expect(DayDate(year: 2028, month: 2, day: 29)!.addingYears(1) == DayDate(year: 2029, month: 2, day: 28))
}
@Test func todayUsesKoreanTime() { // 2026-12-26 15:30 UTC = 12-27 00:30 KST
    #expect(DayDate.today(now: Date(timeIntervalSince1970: 1_798_299_000)).day == 27)
}
@Test func yearEndRecordDate() throws {
    let c = try TradingCalendar.bundled(), r = DayDate(parsing: "20261231")!
    #expect(c.lastBuyDate(recordDate: r) == DayDate(parsing: "20261228"))
    #expect(c.exDate(recordDate: r) == DayDate(parsing: "20261229"))
}
@Test func ordinaryRecordDate() throws {
    #expect(try TradingCalendar.bundled().lastBuyDate(recordDate: DayDate(parsing: "20260821")!) == DayDate(parsing: "20260819"))
}
@Test func uncoveredYearIsApproximate() throws {
    #expect(try TradingCalendar.bundled().isApproximate(DayDate(parsing: "20350105")!))
}
```

- [ ] **Step 5:** CORE 실행 → 타입이 없어 실패하는지 확인
- [ ] **Step 6: 휴장일 파일 작성.** 형식은 `{"coveredYears":[2024,2025,2026,2027],"holidays":["2024-01-01",…]}`이며 평일 휴장일만 넣는다. 2024~2026년은 아래 값을 쓴다. 2026-12-24까지는 실제 거래일 데이터에서 뽑은 값이고, 2026-12-25는 성탄절, 2026-12-31은 KRX가 발표한 연말 휴장일이다.

```
2024: 01-01 02-09 02-12 03-01 04-10 05-01 05-06 05-15 06-06 08-15 09-16 09-17 09-18 10-01 10-03 10-09 12-25 12-31
2025: 01-01 01-27 01-28 01-29 01-30 03-03 05-01 05-05 05-06 06-03 06-06 08-15 10-03 10-06 10-07 10-08 10-09 12-25 12-31
2026: 01-01 02-16 02-17 02-18 03-02 05-01 05-05 05-25 06-03 07-17 08-17 09-24 09-25 10-05 10-09 12-25 12-31
```

  2027년은 KRX의 휴장일 공지에서 옮긴다. 공지가 아직 없으면 `coveredYears`에서 2027을 빼 "휴장일 미반영" 표시가 나오게 한다. 추측한 날짜는 넣지 않는다.
- [ ] **Step 7: `DayDate`, `TradingCalendar` 구현.** `lastBuyDate`는 기준일 당일 또는 직전 거래일에서 2거래일 전, `exDate`는 1거래일 전이다.
- [ ] **Step 8:** CORE 통과. `xcodegen generate` 후 앱 빌드 성공 확인
- [ ] **Step 9: 커밋.** `git status`에 `.env`가 없는지 확인한 뒤 `feat: scaffold app and trading calendar`

---

### Task 2: 거래 기록과 보유 수량

**Files:** Create `Position.swift` · Test `PositionTests.swift`

**Interfaces:**
- Consumes: `DayDate`
- Produces:
  - `enum TradeSide: String, Codable, Sendable { case buy, sell }`
  - `struct TradeEntry: Identifiable, Hashable, Codable, Sendable { let id: UUID; let code: String; let side: TradeSide; let date: DayDate; let quantity: Int; let price: Decimal; let memo: String? }`
  - `struct Position: Equatable, Sendable { let quantity: Int; let averagePrice: Decimal }`
  - `enum PositionError: Error, Equatable { case oversold(on: DayDate), invalidQuantity, invalidPrice }`
  - `enum PositionCalculator { static func position(_: [TradeEntry], asOf: DayDate?) throws -> Position }`

- [ ] **Step 1: 실패하는 테스트 작성.** `buy(날짜, 수량, 단가)`, `sell(...)`은 테스트 도우미다.

```swift
@Test func movingAverageSurvivesSell() throws {
    let p = try PositionCalculator.position([buy("20260105", 10, 1000), buy("20260106", 10, 2000), sell("20260107", 5, 3000)], asOf: nil)
    #expect(p == Position(quantity: 15, averagePrice: 1500))
}
@Test func quantityAsOfDate() throws {
    let t = [buy("20260105", 10, 1000), buy("20260301", 5, 1000)]
    #expect(try PositionCalculator.position(t, asOf: DayDate(parsing: "20260225")).quantity == 10)
}
@Test func sameDayBuyIsAppliedBeforeSell() throws {
    #expect(try PositionCalculator.position([sell("20260105", 5, 1000), buy("20260105", 5, 1000)], asOf: nil).quantity == 0)
}
@Test func removingBuyThatCoversSellIsRejected() {
    #expect(throws: PositionError.oversold(on: DayDate(parsing: "20260107")!)) {
        try PositionCalculator.position([sell("20260107", 5, 1000)], asOf: nil)
    }
}
@Test func rebuyAfterFullSellResetsAverage() throws {
    let t = [buy("20260105", 1, 1000), sell("20260106", 1, 1100), buy("20260107", 1, 3000)]
    #expect(try PositionCalculator.position(t, asOf: nil).averagePrice == 3000)
}
```

  수량 0 이하는 `invalidQuantity`, 단가 음수는 `invalidPrice`인 테스트도 각각 넣는다.
- [ ] **Step 2:** CORE → 실패 확인
- [ ] **Step 3: 구현.** 날짜순, 같은 날은 매수 먼저 적용한다.
- [ ] **Step 4:** CORE → 통과
- [ ] **Step 5: 커밋** `feat: add position calculator`

---

### Task 3: 배당 분석과 12개월 예상

**Files:** Create `Dividend.swift`, `DividendAnalyzer.swift`, `DividendForecaster.swift` · Test `DividendAnalyzerTests.swift`, `DividendForecasterTests.swift`, `DividendSamples.swift`

**Interfaces:**
- Consumes: `DayDate`, `TradingCalendar`, `TradeEntry`, `PositionCalculator`
- Produces:
  - `enum DividendKind: String, Codable, Sendable { case settlement, interim; init(kisName: String) }` (`"결산"`만 settlement)
  - `enum DividendStatus: Sendable { case confirmed, payDatePending, undetermined }`
  - `struct DividendRecord: Hashable, Codable, Sendable { let code: String; let recordDate: DayDate; let kind: DividendKind; let amount: Decimal; let payDate: DayDate?; var status: DividendStatus; var referenceDate: DayDate }` (`status`와 `referenceDate`는 계산 속성. `referenceDate`는 지급일, 없으면 기준일)
  - `struct TrailingDividend: Equatable, Sendable { let reported: Decimal; let normalized: Decimal; let hasOutlier: Bool }`
  - `enum DividendAnalyzer { static func trailing(_: [DividendRecord], asOf: DayDate) -> TrailingDividend; static func normalizedAmount(of: DividendRecord, in: [DividendRecord]) -> Decimal }`
  - `struct ExpectedPayment: Hashable, Sendable { let code: String; let recordDate: DayDate; let payDate: DayDate?; let perShare: Decimal; let quantity: Int; let gross: Decimal; let net: Decimal; let isEstimated: Bool; let isOutlierAdjusted: Bool }`
  - `struct ForecastSummary: Sendable { let payments: [ExpectedPayment]; let confirmedNet: Decimal; let estimatedNet: Decimal; let undatedNet: Decimal; func net(year: Int, month: Int) -> (confirmed: Decimal, estimated: Decimal) }` (`undatedNet`은 `confirmedNet`에도 포함되는 금액 중 지급일이 없는 부분)
  - `enum DividendForecaster { static func forecast(records: [DividendRecord], trades: [TradeEntry], asOf: DayDate, taxRate: Decimal, calendar: TradingCalendar) throws -> ForecastSummary }`

- [ ] **Step 1: 실제 표본 작성.** `DividendSamples.swift`에 `(기준일, 종류, 금액, 지급일)`로 넣는다.

```
KT&G 033780:      20261231 결산 0 – | 20260821 분기 2000 20260907 | 20260227 결산 4600 20260427 | 20251231 결산 0 –
                  20250822 분기 1400 20250908 | 20250228 결산 4200 20250428 | 20240630 분기 1200 20240828
삼성전자우 005935: 20260930 분기 4601 20261127 | 20260630 분기 374 20260828 | 20260331 분기 372 20260529 | 20251231 결산 567 20260417
                  20250930 분기 370 20251119 | 20250630 분기 367 20250820 | 20250331 분기 365 20250520 | 20241231 결산 364 20250418
맥쿼리인프라 088980: 20261231 결산 350 – | 20260630 분기 350 20260828 | 20251231 결산 380 20260227 | 20250630 반기 380 20250829
```

- [ ] **Step 2: 실패하는 테스트 작성** (`asOf`는 별도 표시가 없으면 2026-12-26)

```swift
#expect(DividendAnalyzer.trailing(ktng, asOf: d).reported == 6600)
#expect(DividendAnalyzer.trailing(ktng, asOf: d).hasOutlier == false)
// 4601은 직전 분기 374·372·370·367의 중앙값 371의 2배를 넘는다
#expect(DividendAnalyzer.trailing(samsungPref, asOf: d) == TrailingDividend(reported: 5914, normalized: 1684, hasOutlier: true))
#expect(DividendAnalyzer.trailing(macquarie, asOf: d).reported == 730)
// 1월에도 전년도 결산배당(2026-04-17 지급)이 빠지지 않는다
#expect(DividendAnalyzer.trailing(samsungPref, asOf: DayDate(parsing: "20270115")!).reported == 5914)
```

  예상 테스트(2026-01-05에 매수, 세율 0.154):
  - `ktngForecast`: 10주 → 추정 2건, 지급일 2027-04-27과 2027-09-07, 세전 46,000원과 20,000원, `estimatedNet == 55836`, `confirmedNet == 0`
  - `announcedReplacesEstimate`: KT&G에 `20270226 결산 5000 20270426`을 추가 → 4월은 확정 50,000원 1건뿐이고 추정 결산은 없다
  - `outlierUsesMedian`: 삼성전자우의 2027-11-27 추정 주당 금액은 371, `isOutlierAdjusted == true`
  - `pendingPayDate`: 맥쿼리인프라 10주 → 3,500원이 `undatedNet`에 세후 2,961원으로 들어가고, 2027-02-27 추정과 중복되지 않는다
  - `boughtAfterLastBuyDate`: 2026-08-20 매수 10주, `asOf` 2026-08-25 → KT&G 2026-09-07 지급분은 수량 0이라 목록에 없다
  - `netRoundsDown`: 주당 333원 1주 → 세후 281원
- [ ] **Step 3:** CORE → 실패 확인
- [ ] **Step 4: `DividendAnalyzer` 구현.** 대상은 `referenceDate`가 `(asOf − 365일, asOf]`이고 금액이 0보다 큰 기록이다. 비교 이력은 같은 종류의 이전 확정 배당 최대 4회이며, 2회 미만이면 원래 금액을 쓴다.
- [ ] **Step 5: `DividendForecaster` 구현.** 순서는 다음과 같다.
  1. 발표된 배당(금액 > 0) 중 지급일이 `(asOf, asOf + 365일]`인 것과, 지급일이 없고 기준일이 `asOf − 180일` 이후인 것을 넣는다.
  2. 분석 대상 기록마다 기준일과 지급일을 1년 뒤로 옮겨 추정을 만든다.
  3. 추정과 발표된 배당을 같은 종류, 기준일 차이 90일 이내에서 가까운 쌍부터 일대일로 짝짓고, 짝지어진 추정은 뺀다. 자기 자신을 만든 원본 기록과는 짝짓지 않는다.
  4. 수량은 마지막 매수일이 `asOf` 이전이면 그날 기준, 아니면 현재 기준이다. 수량 0은 뺀다.
- [ ] **Step 6:** CORE → 통과
- [ ] **Step 7: 커밋** `feat: add dividend analysis and forecast`

---

### Task 4: 조건 입력과 판정

**Files:** Create `Criteria.swift`, `Metrics.swift` · Test `CriteriaTests.swift`, `MetricsTests.swift`

**Interfaces:**
- Consumes: `TrailingDividend`
- Produces:
  - `enum CriterionKind: String, CaseIterable, Codable, Sendable { case roe, per, pbr, dividendYield, marketCap; var allowsDecimal: Bool; var title: String; var suffix: String }`
  - `enum CriterionInput: Equatable { case any, value(Decimal), invalid(String); static func parse(_: String, for: CriterionKind) -> CriterionInput }`
  - `struct ScreenCriteria: Equatable, Codable, Sendable { var limits: [CriterionKind: Decimal] }` (없는 항목은 상관없음)
  - `enum MetricValue: Equatable, Sendable { case value(Decimal), negative, unavailable }`
  - `struct PerShare: Equatable, Codable, Sendable { let eps: Decimal; let bps: Decimal }`
  - `struct StockMetrics: Sendable { let values: [CriterionKind: MetricValue]; let reportedYield: Decimal?; let hasOutlier: Bool; let usesCommonStock: Bool }`
  - `enum MetricsBuilder { static func make(price: Decimal, roe: Decimal?, perShare: PerShare?, marketCap: Decimal?, trailing: TrailingDividend, usesCommonStock: Bool) -> StockMetrics }`
  - `enum Verdict: Sendable { case pass, fail, unavailable }`
  - `struct ScreenResult: Sendable { let verdicts: [CriterionKind: Verdict]; let overall: Verdict; let passCount: Int }`
  - `extension ScreenCriteria { func evaluate(_: StockMetrics) -> ScreenResult }`

- [ ] **Step 1: 실패하는 테스트 작성**

```swift
#expect(CriterionInput.parse("", for: .roe) == .any)
#expect(CriterionInput.parse(" 10 ", for: .roe) == .value(10))
#expect(CriterionInput.parse("0.85", for: .pbr) == .value(Decimal(string: "0.85")!))
for (text, kind) in [("10.5", CriterionKind.roe), ("0.855", .pbr), ("-1", .per), ("열", .per), ("1.2.3", .pbr)] {
    guard case .invalid = CriterionInput.parse(text, for: kind) else { Issue.record("\(text)"); continue }
}
```

  판정 테스트:
  - `ktng`: 가격 159500, ROE 12.13, EPS 8973, BPS 89409, 배당 6600, 조건 ROE 10·PER 20·수익률 5 → ROE 충족, PER 충족, 수익률 미충족, `overall == .fail`, `passCount == 2`
  - `boundaries`: ROE가 정확히 10이면 충족, PER이 정확히 20이면 미충족, PBR이 정확히 0.5일 때 조건 0.5는 미충족
  - `unroundedValue`: ROE 9.99는 조건 10에 미충족
  - `emptyCriteria`: 조건이 없으면 `overall == .pass`, `verdicts`는 비어 있음
  - `lossMaker`: EPS −100이면 PER은 `.negative`, 조건 20에 미충족
  - `infraFund`: EPS와 BPS가 0, ROE 없음 → PER·PBR·ROE는 `.unavailable`, 조건 PER 20이면 `overall == .unavailable`
  - `failBeatsUnavailable`: PER 판정 불가이면서 수익률 미충족 → `.fail`
  - `outlierYield`: 가격 157300, 신고 5914, 보정 1684, 조건 3 → 미충족이고 `reportedYield`는 3보다 큼
- [ ] **Step 2:** CORE → 실패 확인
- [ ] **Step 3: 구현.** 비교는 ROE·수익률·시가총액 `>=`, PER·PBR `<`. 값이 0이면 `.unavailable`. PBR은 소수점 둘째 자리까지, 나머지는 정수만 허용한다.
- [ ] **Step 4:** CORE → 통과
- [ ] **Step 5: 커밋** `feat: add screening criteria`

---

### Task 5: 종목 목록 파일

**Files:** Create `ZipReader.swift`, `MasterFileParser.swift`, `Providers.swift`, `HTTPTransport.swift`, `KRXStockDirectory.swift` · Test `MasterFileParserTests.swift`, `KRXStockDirectoryTests.swift`, `Fixtures/kospi_sample.mst.zip`, `Fixtures/kosdaq_sample.mst.zip`

**Interfaces:**
- Consumes: `DayDate`, `DividendRecord`, `PerShare`
- Produces:
  - `enum Market: String, Codable, Sendable { case kospi, kosdaq }`
  - `struct StockListing: Hashable, Codable, Sendable { let code, name: String; let market: Market; let group: String; let isPreferred, isSuspended: Bool; let commonCode: String?; let basePrice: Decimal; let roe: Decimal?; let fiscalMonth: String?; let marketCap: Decimal; var isScreenable: Bool }`
  - `enum ZipReader { static func firstEntry(_: Data) throws -> Data }`
  - `enum MasterFileParser { static func parse(_: Data, market: Market) throws -> [StockListing] }`
  - `protocol HTTPTransport: Sendable { func send(_: URLRequest) async throws -> (Data, HTTPURLResponse) }`, `struct URLSessionTransport: HTTPTransport`
  - `protocol StockDirectory: Sendable { func listings() async throws -> [StockListing] }`, `struct KRXStockDirectory: StockDirectory { init(transport: HTTPTransport, minimumCount: Int = 1000) }`
  - `struct Quote: Equatable, Codable, Sendable { let code: String; let price: Decimal; let perShare: PerShare; let fetchedAt: Date }`
  - `protocol QuoteProvider: Sendable { func quote(code: String) async throws -> Quote }`
  - `protocol DividendProvider: Sendable { func dividends(code: String, from: DayDate, to: DayDate) async throws -> [DividendRecord] }`

레코드는 줄바꿈으로 나뉘고 **바이트 단위 고정폭, cp949**다. 앞부분은 코드 `0..<9`, ISIN `9..<21`, 이름 `21..<(길이−뒷부분)`이다. 뒷부분 안의 위치(시작, 길이):

| 항목 | 코스피(뒷부분 227) | 코스닥(뒷부분 221) |
|---|---|---|
| 그룹 코드 | 0, 2 | 0, 2 |
| 기준가 | 41, 9 | 36, 9 |
| 거래정지(`Y`) | 60, 1 | 55, 1 |
| 우선주(`0`이 아니면 우선주) | 158, 1 | 153, 1 |
| ROE | 195, 9 | 189, 9 |
| 기준년월(`20260930`) | 204, 8 | 198, 8 |
| 시가총액(억 원) | 212, 9 | 206, 9 |

- [ ] **Step 1: 표본 준비.** `https://new.real.download.dws.co.kr/common/master/{kospi,kosdaq}_code.mst.zip`을 새 임시 폴더에 받아, 코스피는 033780·005935·005930·088980과 ETF 1개, 코스닥은 035900·247540의 원본 줄만 남겨 다시 압축한다.
- [ ] **Step 2: 실패하는 테스트 작성.** 값은 2026-12-26 파일 기준이며, 표본을 새로 받아 시세가 달라졌으면 원본 줄의 값으로 기대값을 맞춘다.

```swift
#expect(ktng.name == "KT&G" && ktng.roe == Decimal(string: "12.13") && ktng.fiscalMonth == "202609")
#expect(ktng.basePrice == 162600 && ktng.marketCap == 168795)
#expect(samsungPref.isPreferred && samsungPref.commonCode == "005930" && samsungPref.roe == nil)
#expect(macquarie.group == "IF" && macquarie.isScreenable && macquarie.roe == nil)
#expect(etf.isScreenable == false)
#expect(jyp.name == "JYP Ent." && jyp.roe == 17 && jyp.marketCap == 16735)
#expect(throws: (any Error).self) { try MasterFileParser.parse(truncated, market: .kospi) }
```

  추가 테스트: 음수 ROE `-00004.47` → −4.47, `03473K`의 보통주 코드 → `034730`(끝자리를 0으로), 한쪽 시장 다운로드가 실패하면 `KRXStockDirectory`가 부분 결과 대신 오류를 던짐, 합계가 `minimumCount`보다 적으면 오류.
- [ ] **Step 3:** CORE → 실패 확인
- [ ] **Step 4: 구현.** `ZipReader`는 중앙 디렉터리에서 첫 항목의 위치와 크기를 읽고 `Compression`의 `COMPRESSION_ZLIB`(raw deflate)로 푼다. 저장 방식 0과 8만 지원한다. 레코드 길이가 뒷부분+21 미만이거나 기준가·시가총액이 숫자가 아니면 파일 전체를 오류로 처리한다. `isScreenable`은 그룹이 `ST, RT, IF, FS, DR`이고 거래정지가 아닌 경우다.
- [ ] **Step 5:** CORE → 통과
- [ ] **Step 6: 커밋** `feat: parse stock master files`

---

### Task 6: 한국투자증권 API

**Files:** Create `SecretStore.swift`, `RateLimiter.swift`, `KISTokenProvider.swift`, `KISClient.swift` · Test `KISTokenProviderTests.swift`, `KISClientTests.swift`, `RateLimiterTests.swift`

**Interfaces:**
- Consumes: Task 5의 프로토콜과 `Quote`, Task 3의 `DividendRecord`
- Produces:
  - `protocol SecretStore: Sendable { func read(_: String) throws -> String?; func write(_: String, for: String) throws; func delete(_: String) throws }`, `struct KeychainStore: SecretStore`, 테스트용 `InMemorySecretStore`
  - `struct KISCredentials: Sendable { let appKey, appSecret: String; init?(appKey: String, appSecret: String) }` (앞뒤 공백과 줄바꿈 제거, 비면 nil)
  - `struct CredentialVault: Sendable { init(store: SecretStore); func load() throws -> KISCredentials?; func save(_: KISCredentials) throws; func clear() throws }` (저장·삭제 시 토큰도 삭제)
  - `enum KISError: Error, Equatable { case missingCredentials, invalidCredentials, rateLimited, api(code: String, message: String), malformedResponse }`
  - `protocol Sleeper: Sendable { func sleep(seconds: Double) async throws }`
  - `actor RateLimiter { init(perSecond: Int, maxConcurrent: Int, sleeper: Sleeper); func run<T: Sendable>(_: @Sendable () async throws -> T) async throws -> T }`
  - `actor KISTokenProvider { init(vault:store:transport:sleeper:now:); func token() async throws -> String; func invalidate() }`
  - `struct KISClient: QuoteProvider, DividendProvider { init(vault:tokens:transport:limiter:sleeper:) }`

- [ ] **Step 1: 실패하는 테스트 작성.** 응답을 순서대로 돌려주고 요청을 기록하는 `StubTransport`를 쓴다.
  - `concurrentCallersShareOneToken`: 동시에 10번 `token()` → 토큰 요청 1회
  - `storedTokenIsReused`: 만료 1시간 전 토큰이 저장되어 있으면 요청 0회
  - `tokenRefreshesNearExpiry`: 만료 5분 전이면 새로 발급
  - `tokenRateLimitRetriesOnce`: `EGW00133` 다음 성공 → 60초 대기 1회 후 성공. 두 번 연속이면 `.rateLimited`
  - `pastedKeyIsTrimmed`: `" abc\n"` → `"abc"`
  - `changingKeyDropsToken`: 새 키를 저장하면 이전 토큰이 없어짐
  - `requestRateRetry`: HTTP 500에 본문 `EGW00201`이 2번 온 뒤 성공 → 1초씩 2회 대기 후 성공. 첫 시도 포함 4번 모두 실패하면 `.rateLimited`
  - `expiredTokenRetriesOnce`: `EGW00123`이면 토큰을 버리고 새 토큰으로 한 번 재시도
  - `dividendParsing`: 아래 표본 → 금액 2000, 종류 interim, 지급일 2026-09-07. 빈 지급일은 nil

```json
{"rt_cd":"0","msg_cd":"","msg1":"정상처리 되었습니다.","output1":[{"record_date":"20260821","sht_cd":"033780","divi_kind":"분기","per_sto_divi_amt":"2000","divi_rate":"40.00","divi_pay_dt":"2026/09/07","high_divi_gb":"Y"},{"record_date":"20261231","sht_cd":"033780","divi_kind":"결산","per_sto_divi_amt":"0","divi_rate":"0.00","divi_pay_dt":"","high_divi_gb":""}]}
```

  - `quoteParsing`: `{"rt_cd":"0","output":{"stck_prpr":"159500","eps":"8973.00","bps":"89409.00"}}` → 가격 159500, EPS 8973, BPS 89409
  - `errorsNeverContainSecrets`: 응답 메시지에 키가 섞여 있어도 `String(describing: error)`에 키와 시크릿이 없음
  - `limiter`: 가짜 시간에서 25건 실행 → 어느 1초 구간에도 시작이 10건을 넘지 않고, 동시 실행은 최대 4건
- [ ] **Step 2:** CORE → 실패 확인
- [ ] **Step 3: 구현**
  - 주소 `https://openapi.koreainvestment.com:9443`. 토큰은 `POST /oauth2/tokenP`에 `grant_type=client_credentials`, `appkey`, `appsecret`를 JSON으로 보낸다. 만료 시각 `access_token_token_expired`는 `yyyy-MM-dd HH:mm:ss` 한국 시간이다.
  - 조회 헤더: `authorization: Bearer …`, `appkey`, `appsecret`, `tr_id`, `custtype: P`
  - 배당: `GET /uapi/domestic-stock/v1/ksdinfo/dividend`, `HHKDB669102C0`, `CTS=""`, `GB1=0`, `F_DT`, `T_DT`, `SHT_CD`, `HIGH_GB=""`
  - 현재가: `GET /uapi/domestic-stock/v1/quotations/inquire-price`, `FHKST01010100`, `FID_COND_MRKT_DIV_CODE=J`, `FID_INPUT_ISCD`
  - HTTP 상태와 관계없이 본문의 오류 코드를 먼저 해석한다. Keychain 접근 수준은 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`.
- [ ] **Step 4:** CORE → 통과. `grep -rn "/trading/" Packages DividendApp`이 아무것도 출력하지 않아야 한다.
- [ ] **Step 5: 커밋** `feat: add read-only KIS client`

---

### Task 7: 저장과 데이터 갱신

**Files:** Create `DividendApp/Persistence/Models.swift`, `Persistence/MarketStore.swift`, `Services/RefreshService.swift`, `Services/ScreenerSync.swift`, `Services/AppServices.swift` · Test `MarketStoreTests.swift`, `RefreshServiceTests.swift`, `ScreenerSyncTests.swift`

**Interfaces:**
- Consumes: `DividendCore`의 공개 타입 전부
- Produces:
  - SwiftData 모델: `StockEntity`(code 고유, 종목 파일 항목, `isListed`, `dividendsFetchedAt`, `perShareFetchedAt`), `TradeEntity`, `WatchItemEntity`(memo, targetPrice, createdAt), `DividendEntity`(code+기준일+종류 고유, `apiAmount`, `apiPayDate`, `overrideAmount`, `overridePayDate`), `QuoteEntity`, `CriteriaEntity`
  - `struct WatchEntry: Hashable, Codable, Sendable { let code: String; let memo: String; let targetPrice: Decimal?; let createdAt: Date }`는 백업에서도 쓰므로 패키지의 `Backup.swift`에 둔다
  - `@ModelActor actor MarketStore`: `apply(listings:)`, `apply(dividends:for:fetchedAt:)`, `apply(quote:)`, `setOverride(code:recordDate:kind:amount:payDate:)`, `saveTrade(_: TradeEntry) throws`, `deleteTrade(id:) throws`, `trades(code: String?) -> [TradeEntry]`, `saveWatch(_: WatchEntry)`, `deleteWatch(code:)`, `watchEntries() -> [WatchEntry]`, `criteria() -> ScreenCriteria`, `saveCriteria(_: ScreenCriteria)`, `quote(code:) -> Quote?`, `listing(code:) -> StockListing?`, `dividendRecords(code:) -> [DividendRecord]`, `trackedCodes() -> Set<String>`, `search(_: String) -> [StockListing]`, `watchRows(asOf: DayDate) -> [ScreenRow]`, `screen(_: ScreenCriteria, asOf: DayDate) -> ScreenOutput`
  - `struct ScreenRow: Identifiable, Sendable { let id: String; let listing: StockListing; let metrics: StockMetrics }`, `struct ScreenOutput: Sendable { let matches: [ScreenRow]; let unavailable: [ScreenRow] }`
  - `struct RefreshReport: Sendable { let failedCodes: Set<String>; let error: KISError? }`
  - `actor RefreshService { func refresh(force: Bool) async -> RefreshReport }`
  - `struct SyncProgress: Sendable { enum Phase { case listings, dividends, perShare, done }; let phase: Phase; let completed, total: Int }`
  - `actor ScreenerSync { func run(force: Bool, progress: @Sendable (SyncProgress) -> Void) async throws; func needsSync() async -> Bool }`
  - `@MainActor @Observable final class AppServices` (위 서비스를 조립해 화면에 전달)

- [ ] **Step 1: 실패하는 테스트 작성.** 메모리 저장소와 가짜 공급자를 쓴다.
  - `overrideSurvivesRefresh`: 금액을 2100으로 수정한 뒤 API 값 2000으로 갱신 → `dividendRecords`는 2100
  - `vanishedRowsAreReplaced`: API 응답에서 사라진 행은 지우되, 사용자 수정값이 있는 행은 남긴다
  - `deletingCoveringBuyIsRejected`: 매수 10·매도 5에서 매수 삭제 → `PositionError.oversold`, 기록은 그대로
  - `delistedStockKeepsTrades`: 새 목록에 없는 종목 → `isListed == false`, 거래와 관심 기록 유지
  - `badMasterFileKeepsOldData`: 목록 공급자가 오류를 던지면 기존 종목 수가 그대로
  - `cacheWindows`: 현재가 9분 전·배당 23시간 전이면 호출 0회, `force`면 각각 1회
  - `partialFailure`: 3종목 중 1개 실패 → 2개는 갱신, `failedCodes`에 1개
  - `syncResumes`: 5종목 중 2개를 받고 취소한 뒤 다시 실행 → 남은 3종목만 배당 호출
  - `perShareOnlyForPayers`: 최근 365일 배당이 있는 종목만 현재가 호출. 우선주는 보통주 코드로 호출하고, 여러 우선주가 같은 보통주면 1회
  - `screenUsesMasterPrice`: 추천은 기준가, KT&G 표본에 조건 ROE 10·PER 20 → 일치 목록에 포함
  - `emptyCriteriaListsAllPayers`: 조건이 없으면 배당 종목 전체, 무배당 종목은 제외
- [ ] **Step 2:** APP → 실패 확인
- [ ] **Step 3: 구현.** `ScreenerSync`는 종목 파일(1일), 배당(7일), EPS·BPS(7일) 순으로 오래된 것만 받고, 종목별 완료 시각을 50건마다, 그리고 취소될 때 저장한다. 배당 조회 기간은 3년 전부터 1년 뒤까지다. 한 종목의 실패는 건너뛰고 다음 실행 때 다시 시도하지만, 키 오류나 네트워크 끊김은 전체를 멈춘다.
- [ ] **Step 4:** APP → 통과
- [ ] **Step 5: 커밋** `feat: add persistence and sync`

---

### Task 8: 설정과 보유 화면

**Files:** Create `App/RootView.swift`, `Features/Settings/{SettingsView,CredentialForm}.swift`, `Features/Holdings/{HoldingsView,HoldingDetailView,TradeForm,StockSearchView,HoldingsModel}.swift`, `App/Formatting.swift` · Test `HoldingsModelTests.swift`, `FormattingTests.swift`

**Interfaces:**
- Consumes: `AppServices`, `MarketStore`, `PositionCalculator`, `CredentialVault`
- Produces: `RootView`(탭 순서 배당·보유·추천·관심·설정), `StockSearchView(onSelect: (StockListing) -> Void)`, `TradeForm(listing:editing:)`, `enum Formatting { static func won(_: Decimal) -> String; static func percent(_: Decimal) -> String; static func signedWon(_: Decimal) -> String }`, `struct HoldingRow { listing, position, price: Decimal?, profit: Decimal?, yieldOnCost: Decimal? }`

- [ ] **Step 1: 실패하는 테스트 작성.** `won(3240000) == "3,240,000원"`, `percent(4.138) == "4.1%"`, `signedWon(-500) == "▼ 500원"`, `signedWon(500) == "▲ 500원"`. `HoldingsModel`: 평균 100,000원·KT&G 배당 6,600원 → `yieldOnCost == 6.6`, 시세가 없으면 `profit == nil`, 전량 매도 종목은 목록에서 제외
- [ ] **Step 2:** APP → 실패 확인
- [ ] **Step 3: 설정 화면.** App Key는 일반 칸, App Secret은 가린 칸으로 받고 저장 버튼에서 토큰 발급으로 확인한다. 성공하면 "연결됨", 실패하면 이유를 보여준다. 저장된 값은 다시 표시하지 않는다. 세율 칸의 기본값은 15.4다.
- [ ] **Step 4: 보유 화면.** 첫 줄에 종목명과 수량, 둘째 줄에 평가손익과 매입가 대비 수익률. 상세에는 거래 기록(수정·삭제)과 배당 이력(금액 수정)을 둔다. 막힌 삭제에는 "이 매수를 지우면 {날짜} 매도 수량이 보유 수량보다 많아집니다"를 보여준다. 시세가 없으면 "시세 없음", 비어 있으면 "아직 보유 종목이 없습니다"와 추가 버튼을 둔다. 종목 목록이 없을 때 검색을 열면 목록 파일부터 받는다.
- [ ] **Step 5:** APP → 통과. 시뮬레이터에서 매수 입력, 수정, 막히는 삭제를 직접 실행하고 화면을 캡처해 확인
- [ ] **Step 6: 커밋** `feat: add settings and holdings`

---

### Task 9: 배당 화면

**Files:** Create `Features/Dividend/{DividendView,MonthlyChart,ScheduleList,DividendModel}.swift` · Test `DividendModelTests.swift`

**Interfaces:**
- Consumes: `DividendForecaster`, `TradingCalendar`, `MarketStore`
- Produces: `struct ScheduleItem: Identifiable, Hashable, Sendable { enum Kind { case lastBuy, payment }; let id: String; let code, name: String; let kind: Kind; let date: DayDate; let net: Decimal?; let isAmountKnown, isEstimated, isApproximate: Bool }`, `@MainActor @Observable final class DividendModel { var summary: ForecastSummary?; var schedule: [ScheduleItem] }`

- [ ] **Step 1: 실패하는 테스트 작성.** (`asOf` 2026-12-26, KT&G 10주)
  - 월별 막대는 2026-12부터 2027-12까지 13칸이고 2027-04와 2027-09에만 값이 있음
  - 일정에 2026-12-28 마지막 매수일이 `isAmountKnown == false`로 있음
  - 일정은 날짜순이며 지난 항목은 없음
- [ ] **Step 2:** APP → 실패 확인
- [ ] **Step 3: 구현.** 맨 위에 세후 합계와 "확정 / 추정" 금액. 그래프는 확정은 채운 막대, 추정은 옅은 막대이며 범례를 둔다. "지급일 미정"은 그래프 아래 한 줄로 보여준다. 금액 미정은 "금액 미정", 보정된 추정은 "일시적 배당 제외"로 적는다. 막대마다 VoiceOver 문구("2027년 4월, 추정 38,916원")를 넣는다.
- [ ] **Step 4:** APP → 통과. 시뮬레이터에서 빈 상태, 다크 모드, 가장 큰 글자 크기를 캡처해 확인
- [ ] **Step 5: 커밋** `feat: add dividend dashboard`

---

### Task 10: 추천배당주와 관심 화면

**Files:** Create `Features/Recommend/{RecommendView,CriteriaForm,RecommendModel}.swift`, `Features/Watch/{WatchView,WatchDetailView,WatchModel}.swift` · Test `RecommendModelTests.swift`, `WatchModelTests.swift`

**Interfaces:**
- Consumes: `CriterionInput`, `ScreenCriteria`, `ScreenerSync`, `MarketStore.screen`, `MarketStore.watchRows`
- Produces: `@MainActor @Observable final class RecommendModel { var texts: [CriterionKind: String]; var errors: [CriterionKind: String]; var sort: RecommendSort; var output: ScreenOutput?; var progress: SyncProgress?; func search() async; func reset() async }`, `enum RecommendSort: CaseIterable { case dividendYield, roe, per, pbr, marketCap }`

- [ ] **Step 1: 실패하는 테스트 작성**
  - 처음에는 모든 칸이 비어 있고 조건도 비어 있음
  - ROE에 `10.5` 입력 후 조회 → 오류 문구 "정수로 입력하세요", 조회는 실행되지 않음
  - PBR에 `0.85` 입력 후 조회 → 조건에 0.85 저장, 모델을 새로 만들어도 유지
  - `reset()` → 모든 조건이 비워지고 저장값도 비워짐
  - 정렬: 수익률·ROE·시가총액은 큰 순, PER·PBR은 작은 순, 값이 없는 종목은 항상 뒤
  - 관심 목록은 `passCount`가 큰 순이고, 추천에서 바꾼 조건이 판정에 반영됨
  - 이미 등록한 종목에 ☆을 다시 누르면 등록 해제되고 중복이 생기지 않음. 메모나 목표 매수가가 있으면 해제 전에 확인을 받음
- [ ] **Step 2:** APP → 실패 확인
- [ ] **Step 3: 추천 화면.** 빈 칸의 안내 글자는 "상관없음", PBR만 소수점 키패드, 나머지는 숫자 키패드. 처음 조회할 때 "전 종목 데이터를 받습니다. 약 7분 걸리며 앱을 열어 두어야 합니다"를 알리고, 진행률과 중단 버튼을 보여준다. 수집 중에는 화면이 꺼지지 않게 하고 끝나거나 중단하면 되돌린다. 결과 위에 마지막 갱신일과 "데이터 새로 받기" 버튼, 아래에 "값이 없어 제외 N종목", 맨 아래에 "입력한 조건에 맞는 종목이며 매수 권유가 아닙니다"를 둔다.
- [ ] **Step 4: 관심 화면.** 종목마다 충족 개수와 항목별 `✓`, `✗`, `–`, 목표 매수가 도달 여부를 보여준다. 상세에서 메모와 목표 매수가를 수정하고 "매수 기록"으로 `TradeForm`을 연다. 우선주에는 "보통주 기준", ROE에는 기준년월을 표시한다.
- [ ] **Step 5:** APP → 통과. 시뮬레이터에서 입력, 오류, 진행률, 결과 화면을 캡처해 확인
- [ ] **Step 6: 커밋** `feat: add recommendations and watchlist`

---

### Task 11: 알림과 백업

**Files:** Create `NotificationPlanner.swift`(패키지), `Services/NotificationService.swift`, `Features/Settings/BackupSection.swift` · Modify `Backup.swift`(Task 7에서 생성) · Test `NotificationPlannerTests.swift`, `BackupTests.swift`, `BackupImportTests.swift`(앱)

**Interfaces:**
- Produces:
  - `struct NotificationEvent: Sendable { enum Kind { case lastBuy, payment }; let code, name: String; let kind: Kind; let date: DayDate; let net: Decimal? }`
  - `struct PlannedNotification: Equatable, Sendable { let id: String; let fireDate: Date; let title: String; let body: String }`
  - `enum NotificationPlanner { static func plan(_: [NotificationEvent], now: Date, limit: Int = 64) -> [PlannedNotification] }`
  - `struct DividendOverride: Hashable, Codable, Sendable { let code: String; let recordDate: DayDate; let kind: DividendKind; let amount: Decimal; let payDate: DayDate? }`
  - `struct BackupFile: Codable, Equatable, Sendable { let version: Int; let trades: [TradeEntry]; let watchItems: [WatchEntry]; let overrides: [DividendOverride]; let criteria: ScreenCriteria; let taxRate: Decimal }`
  - `MarketStore.exportBackup(taxRate: Decimal) throws -> BackupFile`, `MarketStore.importBackup(_: BackupFile) throws`

- [ ] **Step 1: 실패하는 테스트 작성**
  - 마지막 매수일 2027-02-24 → 2027-02-21 09:00과 2027-02-24 09:00(한국 시간) 2건, 지급일은 당일 09:00 1건
  - 이미 지난 시각은 빠지고, 100건을 넣으면 가까운 64건만 남음
  - 백업을 저장하고 다시 읽으면 같고, JSON에 `appkey`, `appsecret`, `token`이 없음
  - 가져오기: 초과 매도가 있거나 `version`이 1이 아니면 오류, 기존 기록은 그대로
- [ ] **Step 2:** CORE와 APP → 실패 확인
- [ ] **Step 3: 구현.** 금액이 발표된 배당만 알림 대상으로 넘긴다. 갱신이 끝날 때마다 예약을 모두 새로 만든다. 알림 권한은 설정에서 알림을 켤 때만 요청한다. 가져오기는 파일 전체를 검증한 뒤 "현재 기록을 모두 바꿉니다" 확인을 거쳐 한 번에 교체한다.
- [ ] **Step 4:** CORE와 APP → 통과
- [ ] **Step 5: 커밋** `feat: add notifications and backup`

---

### Task 12: 실제 데이터 확인과 마무리

**Files:** Modify: 확인 중 발견한 문제의 해당 파일 · Create: `README.md`

- [ ] **Step 1:** CORE와 APP 전체 통과. 서로 독립적이므로 동시에 실행한다.
- [ ] **Step 2: 보안 확인.** `git ls-files`에 `.env`가 없고, `grep -rnE "/trading/|TTTC|VTTC" Packages DividendApp`이 비어 있으며, 빌드된 앱 묶음 안에 `.env`가 없다.
- [ ] **Step 3: 실제 연결.** 사용자가 설정 화면에 직접 키를 붙여넣는다. KT&G 배당 이력이 Task 3 표본과 맞는지, 전 종목 수집의 실제 소요 시간과 실패 종목 수를 기록한다.
- [ ] **Step 4: 수치 비교.** KT&G, 기업은행, SK텔레콤, 삼성전자, JYP Ent.의 ROE·PER·PBR·배당수익률을 사용자가 네이버 증권에서 본 값과 비교해 README에 적는다. 차이가 크면 고치기 전에 사용자에게 알린다.
- [ ] **Step 5: 상태 확인.** 비행기 모드에서 마지막 데이터와 조회 시각 표시, 잘못된 키 안내, 큰 글자, 다크 모드, 수집 중단 후 이어받기
- [ ] **Step 6: 아이폰 설치.** 사용자의 Apple 계정으로 서명해 설치하고 앱 아이콘과 이름을 확인한다.
- [ ] **Step 7: README 작성.** 빌드 방법, 키 입력 방법, 휴장일 파일 연간 갱신 방법, 무료 계정의 7일 제한
- [ ] **Step 8: 커밋** `docs: add readme and verification notes`
