import DividendCore
import DividendStore
import Foundation

@MainActor
struct AppServices {
    let app: AppModel
    let recommend: RecommendModel

    static func make() throws -> AppServices {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") { return try DemoData.services() }
        #endif
        let secrets = KeychainStore(), vault = CredentialVault(store: secrets), transport = URLSessionTransport()
        let tokens = KISTokenProvider(vault: vault, store: secrets, transport: transport)
        let client = KISClient(vault: vault, tokens: tokens, transport: transport, limiter: RateLimiter(perSecond: 10, maxConcurrent: 4))
        let dartVault = DARTKeyVault(store: secrets)
        // 짧은 시간에 너무 많이 요청하면 막힐 수 있어 초당 8건으로 제한한다.
        let dart = DARTClient(vault: dartVault, transport: transport, limiter: RateLimiter(perSecond: 8, maxConcurrent: 6))
        return try assemble(
            store: MarketStore(modelContainer: try MarketStore.makeContainer()), directory: KRXStockDirectory(transport: transport),
            quotes: client, dividends: client,
            financials: dart, dart: dart, dartVault: dartVault, vault: vault, tokens: tokens, defaults: .standard, expiry: .installed)
    }

    static func assemble(
        store: MarketStore, directory: any StockDirectory, quotes: any QuoteProvider, dividends: any DividendProvider,
        financials: any FinancialsProvider, dart: DARTClient, dartVault: DARTKeyVault, vault: CredentialVault, tokens: KISTokenProvider, defaults: UserDefaults,
        expiry: InstallExpiry? = nil
    ) throws -> AppServices {
        let sync = ScreenerSync(store: store, directory: directory, quotes: quotes, dividends: dividends, financials: financials)
        return AppServices(
            app: AppModel(
                store: store, refresher: RefreshService(store: store, directory: directory, quotes: quotes, dividends: dividends),
                sync: sync, vault: vault, tokens: tokens, calendar: try .bundled(), dart: dart, dartVault: dartVault, expiry: expiry, defaults: defaults),
            recommend: RecommendModel(store: store, sync: sync))
    }
}
