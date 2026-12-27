import DividendCore
import Foundation

public enum ErrorText {
    public static func describe(_ error: any Error) -> String {
        switch error {
        case KISError.missingCredentials: "설정에서 한국투자증권 API 키를 입력하세요."
        case KISError.invalidCredentials: "API 키가 올바르지 않습니다. 설정에서 다시 입력하세요."
        case KISError.rateLimited: "요청이 많아 잠시 막혔습니다. 1분 뒤 다시 시도하세요."
        case KISError.malformedResponse: "한국투자증권 응답을 읽지 못했습니다."
        case KISError.api(let code, let message): "한국투자증권 오류: \(message) (\(code))"
        case DARTError.missingKey: "설정에서 DART 인증키를 입력하세요."
        case DARTError.invalidKey: "DART 인증키가 올바르지 않습니다. 발급 직후라면 잠시 뒤 다시 시도하세요."
        case DARTError.rateLimited: "DART의 하루 요청 한도를 넘었습니다. 내일 이어서 받으세요."
        case DARTError.unavailable: "DART가 점검 중입니다. 잠시 뒤 다시 시도하세요."
        case DARTError.malformedResponse: "DART 응답을 읽지 못했습니다."
        case DARTError.api(let code): "DART 오류 (\(code))"
        case PositionError.oversold(let day): "\(Formatting.day(day)) 매도 수량이 보유 수량보다 많아집니다."
        case PositionError.invalidQuantity: "수량은 1주 이상이어야 합니다."
        case PositionError.invalidPrice: "단가는 0원 이상이어야 합니다."
        case BackupError.unsupportedVersion: "이 앱에서 읽을 수 없는 백업 버전입니다."
        case BackupError.invalidContent: "백업 파일이 올바르지 않습니다."
        case is MasterFileError, is ZipError: "종목 목록의 형식이 달라 갱신하지 못했습니다. 이전 목록을 사용합니다."
        case let error as URLError where error.isConnectionProblem: "인터넷에 연결되지 않았습니다. 저장된 데이터를 보여줍니다."
        default: "데이터를 받지 못했습니다. 잠시 뒤 다시 시도하세요."
        }
    }
}

extension ErrorText {
    /// 파일을 고르거나 저장할 때의 오류. 사용자가 취소했으면 nil.
    public static func describeFile(_ error: any Error) -> String? {
        switch error {
        case CocoaError.userCancelled: nil
        case CocoaError.fileWriteOutOfSpace: "저장 공간이 부족해 파일을 저장하지 못했습니다."
        case is BackupError, is PositionError: describe(error)
        default: "파일을 저장하거나 읽지 못했습니다. 다른 위치를 골라 다시 시도하세요."
        }
    }
}

extension URLError {
    var isConnectionProblem: Bool {
        [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dataNotAllowed].contains(code)
    }
}

/// 다른 종목을 시도해도 똑같이 실패할 오류인지 여부.
func stopsEverything(_ error: any Error) -> Bool {
    switch error {
    case KISError.missingCredentials, KISError.invalidCredentials, KISError.rateLimited: true
    case DARTError.missingKey, DARTError.invalidKey, DARTError.rateLimited, DARTError.unavailable: true
    case let error as URLError: error.isConnectionProblem
    default: false
    }
}

struct DividendPeriod {
    let from, to: DayDate

    init(today: DayDate) {
        from = today.addingYears(-3)
        to = today.addingYears(1)
    }
}
