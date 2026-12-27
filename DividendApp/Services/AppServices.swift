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
        return try assemble(
            store: MarketStore(modelContainer: try MarketStore.makeContainer()), directory: KRXStockDirectory(transport: transport),
            quotes: client, dividends: client,
            fundamentals: NaverFundamentalsClient(transport: transport), vault: vault, tokens: tokens, defaults: .standard)
    }

    static func assemble(
        store: MarketStore, directory: any StockDirectory, quotes: any QuoteProvider, dividends: any DividendProvider,
        fundamentals: any FundamentalsProvider, vault: CredentialVault, tokens: KISTokenProvider, defaults: UserDefaults
    ) throws -> AppServices {
        let sync = ScreenerSync(store: store, directory: directory, quotes: quotes, dividends: dividends)
        return AppServices(
            app: AppModel(
                store: store, refresher: RefreshService(store: store, directory: directory, quotes: quotes, dividends: dividends),
                sync: sync, vault: vault, tokens: tokens, calendar: try .bundled(), fundamentals: fundamentals, defaults: defaults),
            recommend: RecommendModel(store: store, sync: sync))
    }
}
