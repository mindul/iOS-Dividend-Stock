import Foundation
import Testing
@testable import DividendCore

@Suite struct InstallExpiryTests {
    let expiry = InstallExpiry(date: Date(timeIntervalSince1970: 1_798_893_235)) // 2027-01-02 21:33:55 KST

    @Test func readsDateFromSignedProfile() {
        let plist = #"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>ExpirationDate</key><date>2027-01-02T12:33:55Z</date></dict></plist>"#
        let profile = Data([0x30, 0x82, 0xFF, 0x00]) + Data(plist.utf8) + Data([0xA0, 0x00, 0xFE])
        #expect(InstallExpiry(profile: profile) == expiry)
    }
    @Test func unreadableProfileIsNil() {
        #expect(InstallExpiry(profile: Data()) == nil)
        #expect(InstallExpiry(profile: Data("</plist><?xml".utf8)) == nil)
        #expect(InstallExpiry(profile: Data(#"<?xml version="1.0"?><plist version="1.0"><dict/></plist>"#.utf8)) == nil)
    }
    /// 한국 날짜로 만료 전날 0시부터 알린다.
    @Test func remindsFromTheDayBefore() {
        let dayBefore = DayDate(parsing: "20270101")!.date(hour: 0)
        #expect(!expiry.needsReinstall(now: dayBefore - 1))
        #expect(expiry.needsReinstall(now: dayBefore))
        #expect(expiry.needsReinstall(now: expiry.date + 86_400))
    }
    @Test func messageShowsKoreanTime() {
        #expect(expiry.message.hasPrefix("1월 2일 오후 9:33 이후에는"))
        #expect(expiry.message.contains("그 뒤에 Mac에서 다시 설치하세요"))
    }
}
