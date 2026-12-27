import Foundation

/// 개발용 서명의 만료 시각. 지나면 앱이 열리지 않으므로 전날부터 알린다.
/// 만료 전에 설치하면 Xcode가 아직 유효한 프로파일을 다시 써서 만료 시각이 그대로일 수 있다. 그래서 만료된 뒤에 설치하라고 안내한다.
public struct InstallExpiry: Equatable, Sendable {
    public let date: Date

    public init(date: Date) { self.date = date }

    /// `embedded.mobileprovision`은 서명된 데이터 안에 plist가 그대로 들어 있다. 읽지 못하면 nil.
    public init?(profile: Data) {
        guard let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound], format: nil),
              let date = (plist as? [String: Any])?["ExpirationDate"] as? Date
        else { return nil }
        self.date = date
    }

    /// 만료일 전날부터 참이다. 만료된 뒤에는 앱을 열 수 없어 당일만으로는 늦을 수 있다.
    public func needsReinstall(now: Date) -> Bool {
        DayDate.today(now: now).days(to: .today(now: date)) <= 1
    }

    public var message: String {
        let style = Date.FormatStyle(
            date: .omitted, time: .shortened, locale: Locale(identifier: "ko_KR"), calendar: DayDate.calendar, timeZone: DayDate.calendar.timeZone)
        return "\(Formatting.shortDay(.today(now: date))) \(date.formatted(style)) 이후에는 앱이 열리지 않습니다. "
            + "그 뒤에 Mac에서 다시 설치하세요. 미리 설치하면 만료 시각이 늘지 않을 수 있습니다. 앱을 지우지 않으면 기록은 그대로 남습니다."
    }
}
