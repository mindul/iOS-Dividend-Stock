import Foundation

public struct NotificationEvent: Sendable {
    public enum Kind: String, Sendable { case lastBuy, payment }
    public let code, name: String
    public let kind: Kind
    public let date: DayDate
    public let net: Decimal?
    /// 같은 날 지급되는 배당의 알림을 구분한다.
    public let source: String

    public init(code: String, name: String, kind: Kind, date: DayDate, net: Decimal?, source: String = "") {
        self.code = code
        self.name = name
        self.kind = kind
        self.date = date
        self.net = net
        self.source = source
    }
}

public struct PlannedNotification: Equatable, Sendable {
    public let id: String
    public let fireDate: Date
    public let title: String
    public let body: String
}

public enum NotificationPlanner {
    /// iOS가 예약해 주는 개수(64개)에 맞춰 가까운 순으로 고른다. 재설치 알림은 놓치면 앱을 열 수 없으므로 자리를 먼저 준다.
    public static func plan(_ events: [NotificationEvent], expiry: InstallExpiry? = nil, now: Date, limit: Int = 64) -> [PlannedNotification] {
        let reminder = expiry.map {
            PlannedNotification(
                id: "reinstall", fireDate: DayDate.today(now: $0.date).adding(days: -1).date(hour: 9), title: "곧 앱을 다시 설치해야 합니다", body: $0.message)
        }.flatMap { $0.fireDate > now ? $0 : nil }
        let all = events.flatMap { event in
            let id = "\(event.code)-\(event.kind.rawValue)-\(event.date.compact)\(event.source)"
            let onDay = event.date.date(hour: 9)
            switch event.kind {
            case .lastBuy:
                return [
                    PlannedNotification(
                        id: id + "-3", fireDate: event.date.adding(days: -3).date(hour: 9), title: "\(event.name) 배당 마지막 매수일 3일 전",
                        body: "\(Formatting.shortDay(event.date))까지 사야 이번 배당을 받습니다."),
                    PlannedNotification(
                        id: id, fireDate: onDay, title: "\(event.name) 배당 마지막 매수일", body: "오늘까지 사야 이번 배당을 받습니다."),
                ]
            case .payment:
                let amount = event.net.map { "세후 약 \(Formatting.won($0))이" } ?? "배당금이"
                return [PlannedNotification(id: id, fireDate: onDay, title: "\(event.name) 배당금 지급일", body: "오늘 \(amount) 들어올 예정입니다.")]
            }
        }
        let nearest = all.filter { $0.fireDate > now }.sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }.prefix(limit - (reminder == nil ? 0 : 1))
        return (reminder.map { [$0] } ?? []) + nearest
    }
}
