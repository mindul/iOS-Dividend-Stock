import XCTest

/// 예시 데이터로 실행하므로 실제 API를 부르지 않는다.
@MainActor
final class FlowTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"] + arguments
        app.launch()
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// 큰 글자에서는 이름이 입력칸 위에 놓이므로 아래쪽을 누른다.
    private func tapInput(_ field: XCUIElement) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
    }

    private func buy(_ app: XCUIApplication, _ name: String, quantity: String, price: String) {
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
        app.buttons["완료"].tap()
        if app.textFields["단가"].frame.maxY > app.frame.height * 0.8 { app.swipeUp() }
        tapInput(app.textFields["단가"])
        app.textFields["단가"].typeText(price)
        app.buttons["저장"].tap()
    }

    func testBuyingAStockFillsHoldingsAndDividends() {
        let app = launch("-tab", "holdings")
        XCTAssertTrue(app.staticTexts["아직 보유 종목이 없습니다"].waitForExistence(timeout: 10))
        shoot(app, "1-holdings-empty")
        buy(app, "KT&G", quantity: "10", price: "100000")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS '595,000원'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        shoot(app, "2-holdings")
        row.tap()
        XCTAssertTrue(app.staticTexts["거래 기록"].waitForExistence(timeout: 5))
        shoot(app, "3-holding-detail")
        app.tabBars.buttons["배당"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '55,836원'")).firstMatch.waitForExistence(timeout: 5))
        shoot(app, "4-dividend")
        app.swipeUp()
        shoot(app, "4b-dividend-schedule")
    }

    /// 가장 큰 글자와 다크 모드에서도 내용이 사라지지 않아야 한다.
    func testLargestTextInDarkMode() {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        let app = launch("-tab", "holdings", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        buy(app, "KT&G", quantity: "10", price: "100000")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '595,000원'")).firstMatch.waitForExistence(timeout: 10))
        shoot(app, "11-large-holdings")
        for (tab, name) in [("배당", "12-large-dividend"), ("추천", "13-large-recommend"), ("설정", "14-large-settings")] {
            app.tabBars.buttons[tab].tap()
            shoot(app, name)
        }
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
