import XCTest

/// 예시 데이터로 실행하므로 실제 API를 부르지 않는다.
@MainActor
class DemoTestCase: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"] + arguments
        app.launch()
        return app
    }

    func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 키보드가 사라진 뒤에 다음 칸을 눌러야 숫자 키를 잘못 누르지 않는다.
    func closeKeyboard(_ app: XCUIApplication) {
        let done = app.buttons["완료"]
        // 버튼은 키보드와 함께 올라온다. 자리 잡기 전에 누르면 빈 곳을 누르게 된다.
        let raised = NSPredicate { _, _ in MainActor.assumeIsolated { done.exists && done.frame.maxY < app.frame.height * 0.75 } }
        // Mac 키보드를 쓰는 시뮬레이터에서는 올라오지 않으므로 결과를 따지지 않는다.
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: raised, object: nil)], timeout: 3)
        done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "완료를 눌러도 키보드가 닫히지 않음")
    }

    /// 큰 글자에서는 이름이 입력칸 위에 놓이므로 아래쪽을, 커서가 숫자 끝에 놓이도록 오른쪽을 누른다.
    func tapInput(_ field: XCUIElement) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.8)).tap()
    }

    func buy(_ app: XCUIApplication, _ name: String, quantity: String, price: String) {
        app.navigationBars.buttons["종목 추가"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText(name)
        let result = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        result.tap()
        XCTAssertTrue(app.textFields["수량"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["저장"].isEnabled)
        tapInput(app.textFields["수량"])
        app.textFields["수량"].typeText(quantity)
        closeKeyboard(app)
        if app.textFields["단가"].frame.maxY > app.frame.height * 0.8 { app.swipeUp() }
        tapInput(app.textFields["단가"])
        app.textFields["단가"].typeText(price)
        XCTAssertEqual(app.textFields["단가"].value as? String, Int(price)!.formatted(.number.locale(Locale(identifier: "ko_KR"))))
        app.buttons["저장"].tap()
    }
}

final class FlowTests: DemoTestCase {
    func testBuyingAStockFillsHoldingsAndDividends() {
        let app = launch("-tab", "holdings")
        XCTAssertTrue(app.staticTexts["아직 보유 종목이 없습니다"].waitForExistence(timeout: 10))
        shoot(app, "1-holdings-empty")
        buy(app, "KT&G", quantity: "10", price: "100000")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS '595,000원'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        for text in ["총 매입금액, 1,000,000원", "총 평가금액, 1,595,000원"] { XCTAssertTrue(app.staticTexts[text].exists, text) }
        shoot(app, "2-holdings")
        row.tap()
        XCTAssertTrue(app.staticTexts["거래 기록"].waitForExistence(timeout: 5))
        let link = app.descendants(matching: .any).matching(identifier: "네이버증권으로 이동").firstMatch
        XCTAssertTrue(link.exists)
        XCTAssertGreaterThan(link.frame.minY, app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '매입가 대비 배당수익률'")).firstMatch.frame.minY)
        XCTAssertLessThan(link.frame.minY, app.staticTexts["거래 기록"].frame.minY)
        shoot(app, "3-holding-detail")
        app.tabBars.buttons["배당"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '55,836원'")).firstMatch.waitForExistence(timeout: 5))
        let past = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '지난 12개월 배당금'")).firstMatch
        let next = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '앞으로 12개월 예상 배당금'")).firstMatch
        XCTAssertTrue(past.exists && next.exists)
        XCTAssertLessThan(past.frame.minY, next.frame.minY)
        shoot(app, "4-dividend")
        app.swipeUp()
        shoot(app, "4b-dividend-schedule")
    }

    func testScreeningThenWatching() {
        let app = launch("-tab", "recommend")
        let roe = app.textFields["ROE % 이상"]
        XCTAssertTrue(roe.waitForExistence(timeout: 10))
        XCTAssertEqual(roe.value as? String, "상관없음")
        roe.tap()
        roe.typeText("10")
        app.textFields["PER 미만"].tap()
        app.textFields["PER 미만"].typeText("20")
        app.buttons["조회"].tap()
        if app.alerts.buttons["받기"].waitForExistence(timeout: 5) {
            shoot(app, "5-consent")
            app.alerts.buttons["받기"].tap()
        }
        let star = app.buttons["KT&G 관심종목 등록"]
        XCTAssertTrue(star.waitForExistence(timeout: 10))
        shoot(app, "6-recommend")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'KT&G' AND label CONTAINS 'PER'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '조회' AND label CONTAINS '최근 결산 실적 기준'")).firstMatch.waitForExistence(timeout: 5))
        let link = app.descendants(matching: .any).matching(identifier: "네이버증권으로 이동").firstMatch
        XCTAssertTrue(link.exists)
        XCTAssertGreaterThan(link.frame.minY, app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '시가총액'")).firstMatch.frame.minY)
        shoot(app, "6b-detail-unwatched")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        star.tap()
        XCTAssertTrue(app.buttons["KT&G 관심종목 해제"].waitForExistence(timeout: 5))
        app.tabBars.buttons["관심"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '2/2 충족'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '159,500원'")).firstMatch.waitForExistence(timeout: 5))
        shoot(app, "7-watch")
        app.buttons.matching(NSPredicate(format: "label CONTAINS '2/2 충족'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["관심 메모"].waitForExistence(timeout: 5))
        shoot(app, "8-stock-detail")
    }

    func testDeletingSelectedHoldings() {
        let app = launch("-tab", "holdings")
        XCTAssertTrue(app.staticTexts["아직 보유 종목이 없습니다"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["편집"].exists)
        XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["배당", "보유", "관심", "추천", "설정"])
        func row(_ name: String) -> XCUIElement { app.cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch }
        for name in ["KT&G", "기업은행"] {
            buy(app, name, quantity: "10", price: "100000")
            XCTAssertTrue(row(name).waitForExistence(timeout: 10))
        }
        app.buttons["편집"].tap()
        XCTAssertTrue(app.buttons["삭제"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["삭제"].isEnabled)
        row("KT&G").tap()
        XCTAssertTrue(app.navigationBars["1개 선택"].waitForExistence(timeout: 5))
        shoot(app, "19-holdings-editing")
        app.buttons["삭제"].tap()
        XCTAssertTrue(app.buttons["1개 삭제"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["보유종목에서 삭제할까요?"].exists)
        shoot(app, "20-holdings-confirm")
        app.buttons["1개 삭제"].tap()
        XCTAssertTrue(row("KT&G").waitForNonExistence(timeout: 5))
        XCTAssertTrue(row("기업은행").exists)
        // 편집이 끝나면 다시 상세 화면으로 들어갈 수 있다.
        row("기업은행").tap()
        XCTAssertTrue(app.staticTexts["거래 기록"].waitForExistence(timeout: 5))
    }

    func testDeletingSelectedWatches() {
        let app = launch("-tab", "watch")
        XCTAssertTrue(app.buttons["종목 찾기"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["편집"].exists)
        for name in ["KT&G", "기업은행"] {
            app.navigationBars.buttons["관심종목 추가"].tap()
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.tap()
            search.typeText(name)
            let result = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 5))
            result.tap()
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.waitForExistence(timeout: 5)
                || app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.exists)
            XCTAssertTrue(app.searchFields.firstMatch.waitForNonExistence(timeout: 5))
        }
        func row(_ name: String) -> XCUIElement { app.cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch }
        XCTAssertTrue(row("KT&G").exists && row("기업은행").exists)
        shoot(app, "16-watch-two")
        app.buttons["편집"].tap()
        let delete = app.buttons["삭제"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        XCTAssertFalse(delete.isEnabled)
        row("KT&G").tap()
        XCTAssertTrue(app.navigationBars["1개 선택"].waitForExistence(timeout: 5))
        shoot(app, "17-watch-editing")
        delete.tap()
        let confirm = app.buttons["1개 삭제"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        shoot(app, "18-watch-confirm")
        confirm.tap()
        XCTAssertTrue(row("KT&G").waitForNonExistence(timeout: 5))
        XCTAssertTrue(row("기업은행").exists)
        // 하나를 지운 뒤에는 편집이 끝난다. 이어서 전체 선택으로 모두 지운다.
        XCTAssertTrue(app.buttons["편집"].waitForExistence(timeout: 5))
        app.buttons["편집"].tap()
        app.buttons["전체 선택"].tap()
        app.buttons["삭제"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.buttons["종목 찾기"].waitForExistence(timeout: 5))
    }

    /// 저장 창에는 파일 이름이 나오지 않는다. 이름은 단위 테스트로 확인한다.
    func testBackupIsSaved() {
        let app = launch("-tab", "settings")
        let export = app.buttons["내보내기"]
        XCTAssertTrue(app.staticTexts["배당소득세율"].waitForExistence(timeout: 10))
        for _ in 0..<3 where !(export.exists && export.isHittable) { app.swipeUp() }
        export.tap()
        let save = app.buttons["저장"]
        // 시스템 저장 창은 처음 열 때 오래 걸릴 수 있다.
        XCTAssertTrue(save.waitForExistence(timeout: 45))
        save.tap()
        // 같은 분에 다시 저장하면 이름이 같아 iOS가 대치할지 묻는다.
        let replace = app.buttons["대치"]
        if replace.waitForExistence(timeout: 3) { replace.tap() }
        XCTAssertTrue(app.staticTexts["백업 파일을 저장했습니다."].waitForExistence(timeout: 10))
    }

    func testMissingKeyLeadsToSettings() {
        let app = launch("-nokey")
        XCTAssertTrue(app.buttons["설정 열기"].waitForExistence(timeout: 10))
        shoot(app, "9-no-key")
        app.buttons["설정 열기"].tap()
        XCTAssertTrue(app.textFields["App Key"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["연결"].isEnabled)
        shoot(app, "10-settings")
    }
}

final class StateTests: DemoTestCase {
    /// 가장 큰 글자와 다크 모드에서도 내용이 사라지지 않아야 한다.
    func testLargestTextInDarkMode() {
        let app = launch("-tab", "holdings", "-dark", "YES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        buy(app, "KT&G", quantity: "10", price: "100000")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '595,000원'")).firstMatch.waitForExistence(timeout: 10))
        shoot(app, "11-large-holdings")
        for (tab, name) in [("배당", "12-large-dividend"), ("추천", "13-large-recommend"), ("설정", "14-large-settings")] {
            app.tabBars.buttons[tab].tap()
            shoot(app, name)
        }
    }

    func testDeletingACoveredBuyIsExplained() {
        let app = launch("-tab", "holdings", "-dark", "YES")
        buy(app, "KT&G", quantity: "10", price: "100000")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS '595,000원'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        // 매도 5주를 추가한다.
        app.buttons["거래 추가"].tap()
        XCTAssertTrue(app.buttons["매도"].waitForExistence(timeout: 5))
        app.buttons["매도"].tap()
        tapInput(app.textFields["수량"])
        app.textFields["수량"].typeText("5")
        closeKeyboard(app)
        tapInput(app.textFields["단가"])
        app.textFields["단가"].typeText("150000")
        app.buttons["저장"].tap()
        let buyRow = app.buttons.matching(NSPredicate(format: "label CONTAINS '10주 × 100,000원'")).firstMatch
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '5주 × 150,000원'")).firstMatch.waitForExistence(timeout: 5))
        buyRow.swipeLeft()
        app.buttons["삭제"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        shoot(app, "15-blocked-delete")
        app.alerts.buttons["확인"].tap()
        XCTAssertTrue(buyRow.waitForExistence(timeout: 5))
        // 매수 수량을 고친다.
        buyRow.tap()
        XCTAssertEqual(app.textFields["수량"].value as? String, "10")
        tapInput(app.textFields["수량"])
        app.textFields["수량"].typeText("1")
        // 커서가 숫자 앞에 놓일 수도 있어 입력된 값을 읽어 비교한다.
        let edited = app.textFields["수량"].value as? String ?? ""
        XCTAssertEqual(edited.count, 3)
        app.buttons["저장"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "\(edited)주 × 100,000원")).firstMatch.waitForExistence(timeout: 5))
    }

    /// 글자를 크게 써도 정렬과 지표는 한 줄이어야 한다.
    func testLargeTextStaysOnOneLine() {
        let app = launch("-tab", "recommend", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL")
        XCTAssertTrue(app.textFields["ROE % 이상"].waitForExistence(timeout: 10))
        app.swipeUp()
        app.textFields["시가총액 억 이상"].tap()
        app.textFields["시가총액 억 이상"].typeText("10000")
        XCTAssertEqual(app.textFields["시가총액 억 이상"].value as? String, "10,000")
        app.textFields["PER 미만"].tap()
        app.textFields["PER 미만"].typeText("20")
        closeKeyboard(app)
        app.buttons["조회"].tap()
        if app.alerts.buttons["받기"].waitForExistence(timeout: 5) { app.alerts.buttons["받기"].tap() }
        let sort = app.buttons["정렬"]
        XCTAssertTrue(sort.waitForExistence(timeout: 10))
        XCTAssertEqual(sort.value as? String, "수익률 높은 순")
        XCTAssertLessThan(sort.frame.height, 45)
        app.swipeUp()
        shoot(app, "21-one-line-recommend")
        let star = app.buttons["KT&G 관심종목 등록"]
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        star.tap()
        app.tabBars.buttons["관심"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '159,500원'")).firstMatch.waitForExistence(timeout: 5))
        shoot(app, "22-one-line-watch")
    }

    /// 빠르게 입력하거나 지워도 숫자가 빠지거나 늘지 않아야 한다.
    func testGroupedInputKeepsEveryDigit() {
        let app = launch("-tab", "recommend")
        let cap = app.textFields["시가총액 억 이상"]
        XCTAssertTrue(cap.waitForExistence(timeout: 10))
        cap.tap()
        var typed = ""
        for part in ["10000", "2345"] {
            cap.typeText(part)
            typed += part
            XCTAssertEqual(cap.value as? String, Int(typed)!.formatted(.number.locale(Locale(identifier: "ko_KR"))))
        }
        for _ in 0..<4 {
            cap.typeText(XCUIKeyboardKey.delete.rawValue)
            typed.removeLast()
            XCTAssertEqual(cap.value as? String, Int(typed)!.formatted(.number.locale(Locale(identifier: "ko_KR"))))
        }
        cap.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5))
        for number in ["987654321", "1000", "50000000"] {
            cap.typeText(number)
            XCTAssertEqual(cap.value as? String, Int(number)!.formatted(.number.locale(Locale(identifier: "ko_KR"))))
            cap.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: number.count))
        }
        XCTAssertEqual(cap.value as? String, "상관없음")
        // 조회를 누르면 키보드가 내려간다.
        cap.typeText("10000")
        shoot(app, "23-grouped-input")
        app.swipeUp()
        app.buttons["조회"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
    }

    func testDecimalROEShowsAnError() {
        let app = launch("-tab", "recommend", "-dark", "YES")
        let roe = app.textFields["ROE % 이상"]
        XCTAssertTrue(roe.waitForExistence(timeout: 10))
        roe.tap()
        roe.typeText("10.5")
        app.buttons["조회"].tap()
        XCTAssertTrue(app.staticTexts["정수로 입력하세요"].waitForExistence(timeout: 5))
        shoot(app, "16-input-error")
    }

    func testReinstallReminderAppearsOnLaunch() {
        let app = launch("-expiring")
        let alert = app.alerts["곧 앱을 다시 설치해야 합니다"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        shoot(app, "24-reinstall")
        alert.buttons["확인"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        // 같은 날 다시 돌아와도 되풀이하지 않는다.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertFalse(alert.waitForExistence(timeout: 3))
    }

    func testWelcomeGivesWayThenReminds() {
        let app = launch("-welcome", "8", "-expiring")
        let welcome = app.buttons["welcome"]
        let alert = app.alerts["곧 앱을 다시 설치해야 합니다"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 5))
        XCTAssertFalse(alert.exists)
        shoot(app, "25-welcome")
        XCTAssertTrue(welcome.waitForNonExistence(timeout: 15))
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["확인"].tap()
        XCTAssertTrue(app.tabBars.buttons["배당"].isHittable)
        // 잠깐 나갔다 돌아올 때는 다시 나오지 않는다.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertFalse(welcome.waitForExistence(timeout: 2))
    }

    func testTappingSkipsWelcome() {
        let app = launch("-welcome", "60", "-dark", "YES", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        let welcome = app.buttons["welcome"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 5))
        shoot(app, "26-welcome-large")
        welcome.tap()
        XCTAssertTrue(welcome.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["배당"].isHittable)
    }

    func testDARTFillsMissingMetrics() {
        let app = launch("-tab", "recommend")
        XCTAssertTrue(app.buttons["조회"].waitForExistence(timeout: 10))
        app.buttons["조회"].tap()
        if app.alerts.buttons["받기"].waitForExistence(timeout: 5) { app.alerts.buttons["받기"].tap() }
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS '광주신세계' AND label CONTAINS 'PER 5.3'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.staticTexts["ROE, 5.8%"].waitForExistence(timeout: 10))
        for text in ["PER, 5.3", "PBR, 0.31"] { XCTAssertTrue(app.staticTexts[text].exists, text) }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ROE·PER·PBR은 DART 2026년 9월까지 1년 실적 기준'")).firstMatch.exists)
        shoot(app, "27-dart-filled")
    }

    func testSplitIsExplainedAndDividendsAreAdjusted() {
        let app = launch("-tab", "holdings", "-split")
        buy(app, "KT&G", quantity: "10", price: "100000")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS '595,000원'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '액면분할이 있었습니다' AND label CONTAINS '수량은 ×5, 단가는 ÷5'")).firstMatch.waitForExistence(timeout: 5))
        shoot(app, "29-split-holding")
        app.swipeUp()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '주당 4,600원' AND label CONTAINS '지금 주식 기준 주당 920원'")).firstMatch.waitForExistence(timeout: 5))
        shoot(app, "30-split-history")
        app.tabBars.buttons["배당"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '11,167원'")).firstMatch.waitForExistence(timeout: 5))
    }

    func testDARTKeySection() {
        let app = launch("-tab", "settings")
        XCTAssertTrue(app.staticTexts["DART 연결됨"].waitForExistence(timeout: 10))
        let change = app.buttons["DART 키 바꾸기"]
        XCTAssertFalse(change.isEnabled)
        // 시뮬레이터는 보안 입력칸에 글자를 이어서 넣지 못한다. 실제로 쓰는 방법인 붙여넣기로 확인한다.
        UIPasteboard.general.string = String(repeating: "a", count: 40)
        let field = app.secureTextFields["DART 인증키"]
        field.tap()
        let paste = app.menuItems.matching(NSPredicate(format: "label IN {'붙여넣기', 'Paste'}")).firstMatch
        if !paste.waitForExistence(timeout: 2) { field.press(forDuration: 1.2) }
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        paste.tap()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: change)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        closeKeyboard(app)
        change.tap()
        // 예시 데이터는 접속을 거부하므로 이전 키가 남고 이유가 보여야 한다.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '데이터를 받지 못했습니다'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["DART 연결됨"].exists)
        shoot(app, "28-dart-settings")
    }
}
