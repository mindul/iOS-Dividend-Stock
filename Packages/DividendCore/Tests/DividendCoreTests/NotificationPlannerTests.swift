import Foundation
import Testing
@testable import DividendCore

@Suite struct NotificationPlannerTests {
    let now = Date(timeIntervalSince1970: 1_798_243_200) // 2026-12-26 09:00 KST
    func event(_ kind: NotificationEvent.Kind, _ date: DayDate) -> NotificationEvent {
        NotificationEvent(code: "033780", name: "KT&G", kind: kind, date: date, net: kind == .payment ? 38916 : nil)
    }
    @Test func lastBuyHasTwoReminders() {
        let d = DayDate(parsing: "20270224")!
        let plan = NotificationPlanner.plan([event(.lastBuy, d)], now: now)
        #expect(plan.map(\.fireDate) == [DayDate(parsing: "20270221")!.date(hour: 9), d.date(hour: 9)])
        #expect(Set(plan.map(\.id)).count == 2)
    }
    @Test func paymentIsSameDay() {
        let d = DayDate(parsing: "20270427")!
        let plan = NotificationPlanner.plan([event(.payment, d)], now: now)
        #expect(plan.map(\.fireDate) == [d.date(hour: 9)])
        #expect(plan.first?.body.contains("38,916원") == true)
    }
    @Test func pastTimesAreDropped() {
        #expect(NotificationPlanner.plan([event(.lastBuy, DayDate(parsing: "20261228")!)], now: now).count == 1)
        #expect(NotificationPlanner.plan([event(.payment, DayDate(parsing: "20261226")!)], now: now).isEmpty)
    }
    @Test func keepsTheNearest64() {
        let start = DayDate(parsing: "20270101")!
        let plan = NotificationPlanner.plan((0..<100).reversed().map { event(.payment, start.adding(days: $0)) }, now: now)
        #expect(plan.count == 64)
        #expect(plan.last?.fireDate == start.adding(days: 63).date(hour: 9))
    }
    /// 배당 일정이 아무리 많아도 재설치 알림은 빠지지 않는다.
    @Test func reinstallReminderAlwaysFits() {
        let start = DayDate(parsing: "20261227")!, expiry = InstallExpiry(date: DayDate(parsing: "20270301")!.date(hour: 14))
        let plan = NotificationPlanner.plan((0..<100).map { event(.payment, start.adding(days: $0)) }, expiry: expiry, now: now)
        #expect(plan.count == 64)
        let reminder = plan.first { $0.id == "reinstall" }
        #expect(reminder?.fireDate == DayDate(parsing: "20270228")!.date(hour: 9))
        #expect(reminder?.body == expiry.message)
    }
    @Test func pastReinstallReminderIsDropped() {
        let expiry = InstallExpiry(date: DayDate(parsing: "20261227")!.date(hour: 8))
        #expect(NotificationPlanner.plan([], expiry: expiry, now: now).isEmpty)
    }
}
