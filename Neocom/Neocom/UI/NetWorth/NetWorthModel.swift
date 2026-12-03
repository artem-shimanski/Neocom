import AssetsKit
import BusinessKit
import Foundation
import LiteRow
import Observation
import SDEKit
import TrainingKit

/// One pilot's estimated worth: the wallet, the assets at average prices, the open market orders
/// and the implants in every clone. Reads the owners' snapshots; the asset valuation is built off
/// the main actor, once per assets and prices revision.
///
/// Items listed in sell orders are not in the asset list and buy-order escrow is not in the
/// wallet, so the parts add up without counting anything twice.
@Observable
@MainActor
final class NetWorthModel {
    enum Part: Int, CaseIterable, Identifiable {
        case wallet
        case assets
        case orders
        case implants

        var id: Self { self }
    }

    /// Where a part stands. A part with a value counts as loaded while a refresh runs.
    enum PartState {
        case loaded
        case loading
        case failed(any Error)
        case missingScope

        var isLoaded: Bool {
            if case .loaded = self { return true }
            return false
        }
    }

    struct Implants: Equatable {
        var active: Double
        var activeCount: Int
        var jumpClones: Double
        var jumpCloneCount: Int
        var jumpCloneImplantCount: Int

        var total: Double { active + jumpClones }
    }

    /// What a valuation was built from.
    struct ValuationKey: Hashable {
        var assets: Int
        var prices: Int
    }

    let characterSheet: CharacterSheet
    let assets: AssetsSheet
    let orders: OrdersSheet
    let market: MarketSheet
    let hasWalletScope: Bool

    /// `nil` until the first valuation finishes; the previous one stays while a newer one builds.
    private(set) var valuation: AssetValuation?
    private(set) var valuationError: (any Error)?
    /// Type names of the valued assets.
    private(set) var typeNames: [Int64: String] = [:]

    @ObservationIgnored private let database: SDEDatabase
    @ObservationIgnored private var valuedKey: ValuationKey?
    @ObservationIgnored private var building: (key: ValuationKey, task: Task<Void, Never>)?
    @ObservationIgnored private var memoOrders: (revision: Int, summary: OrdersSummary)?

    init(characterSheet: CharacterSheet, assets: AssetsSheet, orders: OrdersSheet, market: MarketSheet,
         hasWalletScope: Bool, database: SDEDatabase) {
        self.characterSheet = characterSheet
        self.assets = assets
        self.orders = orders
        self.market = market
        self.hasWalletScope = hasWalletScope
        self.database = database
    }

    // MARK: - Parts

    var prices: [Int64: Double]? { market.prices.value?.average }

    var valuationKey: ValuationKey {
        ValuationKey(assets: assets.revision, prices: market.prices.revision)
    }

    var walletBalance: Double? { characterSheet.profile?.balance }

    var ordersSummary: OrdersSummary? {
        guard let value = orders.open.value else { return nil }
        let revision = orders.open.revision
        if let memoOrders, memoOrders.revision == revision { return memoOrders.summary }
        let summary = OrdersSummary(value.orders, now: .now)
        memoOrders = (revision, summary)
        return summary
    }

    var implants: Implants? {
        guard let prices, let active = characterSheet.snapshot?.implants,
              let clones = characterSheet.profile?.jumpClones else { return nil }
        func worth(_ types: [TypeID]) -> Double {
            types.reduce(0) { $0 + (prices[Int64($1.rawValue)] ?? 0) }
        }
        return Implants(active: worth(active), activeCount: active.count,
                        jumpClones: clones.reduce(0) { $0 + worth($1.implants) },
                        jumpCloneCount: clones.count,
                        jumpCloneImplantCount: clones.reduce(0) { $0 + $1.implants.count })
    }

    func value(of part: Part) -> Double? {
        switch part {
        case .wallet: walletBalance
        case .assets: valuation?.total
        case .orders: ordersSummary.map { $0.sellTotal + $0.escrow }
        case .implants: implants?.total
        }
    }

    func state(of part: Part) -> PartState {
        switch part {
        case .wallet:
            if !hasWalletScope { return .missingScope }
            if walletBalance != nil { return .loaded }
            if characterSheet.profile != nil { return .failed(NetWorthError.walletUnavailable) }
            return Self.pending(characterSheet.profileState)
        case .assets:
            if assets.value == nil {
                if assets.state.isForbidden { return .missingScope }
                return Self.pending(assets.state)
            }
            if prices == nil { return Self.pending(market.prices.state) }
            if let valuationError, valuation == nil { return .failed(valuationError) }
            return valuation == nil ? .loading : .loaded
        case .orders:
            if orders.isMissingScope { return .missingScope }
            return orders.open.value != nil ? .loaded : Self.pending(orders.open.state)
        case .implants:
            if implants != nil { return .loaded }
            if characterSheet.snapshot == nil, case .failed = characterSheet.state { return Self.pending(characterSheet.state) }
            if characterSheet.profile == nil, case .failed = characterSheet.profileState {
                return Self.pending(characterSheet.profileState)
            }
            if prices == nil, case .failed = market.prices.state { return Self.pending(market.prices.state) }
            return .loading
        }
    }

    private static func pending<Value>(_ state: ESISnapshot<Value>.State) -> PartState {
        if let error = state.error { return .failed(error) }
        return .loading
    }

    /// The parts that have a value, added up.
    var total: Double {
        Part.allCases.reduce(0) { $0 + (value(of: $1) ?? 0) }
    }

    /// Whether every part is in; otherwise `total` leaves something out.
    var isComplete: Bool {
        Part.allCases.allSatisfy { state(of: $0).isLoaded }
    }

    /// The oldest fetch behind the total.
    var fetchedAt: Date? {
        [characterSheet.profileFetchedAt, characterSheet.fetchedAt, assets.fetchedAt, orders.open.fetchedAt,
         market.prices.fetchedAt].compactMap { $0 }.min()
    }

    var isRefreshing: Bool {
        characterSheet.profileState.isLoading || characterSheet.state.isLoading || assets.state.isLoading
            || orders.open.state.isLoading || market.prices.state.isLoading
    }

    func category(_ id: Int64) -> AssetValuation.CategoryValue? {
        valuation?.categories.first { $0.categoryID == id }
    }

    func typeName(_ typeID: Int64) -> String {
        typeNames[typeID] ?? assets.value?.typeNames[typeID] ?? String(localized: "Unknown Type")
    }

    // MARK: - Loading

    func ensureFresh() async {
        async let training: Void = characterSheet.ensureFresh()
        async let profile: Void = characterSheet.ensureProfileFresh()
        async let assets: Void = assets.ensureFresh()
        async let orders: Void = orders.ensureOpenFresh()
        async let prices: Void = market.ensurePricesFresh()
        _ = await (training, profile, assets, orders, prices)
    }

    /// Pull-to-refresh: every part ignores its TTL; average prices change daily and keep theirs.
    func refresh() async {
        async let sheet: Void = characterSheet.refresh()
        async let assets: Void = assets.refresh()
        async let orders: Void = orders.refreshOpen()
        async let prices: Void = market.ensurePricesFresh()
        _ = await (sheet, assets, orders, prices)
    }

    /// Values the assets if they or the prices changed since the last valuation. Callers of the
    /// same key share one build; a build of an older key does not replace a newer result.
    func revalueIfNeeded() async {
        guard let value = assets.value, let prices else { return }
        let key = valuationKey
        if valuedKey == key { return }
        if let building, building.key == key {
            await building.task.value
            return
        }
        let database = database
        let task = Task {
            do {
                let (valuation, names) = try await Self.value(value, prices: prices, database: database)
                // A build of newer data finished first.
                if let valuedKey, valuedKey.assets >= key.assets, valuedKey.prices >= key.prices { return }
                self.valuation = valuation
                typeNames = names
                valuedKey = key
                valuationError = nil
            } catch {
                valuationError = error
            }
        }
        building = (key, task)
        await task.value
        if building?.key == key { building = nil }
    }

    private static func value(_ value: ESIAssets, prices: [Int64: Double],
                              database: SDEDatabase) async throws -> (AssetValuation, [Int64: String]) {
        let typeIDs = Array(Set(value.records.map(\.typeID)))
        let typeQueries = stride(from: 0, to: typeIDs.count, by: chunk).map { start in
            AssetsBrowser.types(typeIDs[start..<min(start + chunk, typeIDs.count)].map { TypeID(rawValue: UInt32(clamping: $0)) })
        }
        let typeRows = try await database.database.read { reader in
            try typeQueries.flatMap { try reader.fetchAll($0) }
        }
        let groupIDs = Array(Set(typeRows.map(\.groupID)))
        let groupQueries = stride(from: 0, to: groupIDs.count, by: chunk).map { start in
            AssetsBrowser.groups(Array(groupIDs[start..<min(start + chunk, groupIDs.count)]))
        }
        let groupRows = try await database.database.read { reader in
            try groupQueries.flatMap { try reader.fetchAll($0) }
        }

        var groups: [GroupID: GroupHeader] = [:]
        for row in groupRows { groups[row.id] = row }
        var categories: [Int64: (id: Int64, name: String?)] = [:]
        var names = value.typeNames
        for row in typeRows {
            let typeID = Int64(row.id.rawValue)
            names[typeID] = row.name
            if let group = groups[row.groupID] {
                categories[typeID] = (Int64(group.categoryID.rawValue), group.categoryName)
            }
        }
        return (await valuation(value.records, categories: categories, prices: prices), names)
    }

    /// Ids per `IN (…)`, below SQLite's bound-parameter limit.
    private static let chunk = 500

    @concurrent
    private static func valuation(_ records: [AssetRecord], categories: [Int64: (id: Int64, name: String?)],
                                  prices: [Int64: Double]) async -> AssetValuation {
        AssetValuation.value(records: records, category: { categories[$0] }, prices: prices)
    }
}

enum NetWorthError: LocalizedError {
    case walletUnavailable

    var errorDescription: String? {
        switch self {
        case .walletUnavailable: String(localized: "The wallet balance could not be loaded.")
        }
    }
}
