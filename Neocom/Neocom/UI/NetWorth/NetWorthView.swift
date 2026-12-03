import AssetsKit
import BusinessKit
import LiteRowUI
import SDEKit
import SwiftUI

/// The Net Worth section: one pilot's wallet, assets, open market orders and implants as an
/// estimate in ISK, with each part's share. Corporation assets, the PLEX vault, contracts and
/// industry jobs are not counted.
struct NetWorthView: View {
    var body: some View {
        SDESectionView { database in
            NetWorthBody(database: database)
        }
        .hudScreen()
        .navigationTitle("Net Worth")
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum NetWorthRoute: Hashable {
    /// The valued types of one asset category.
    case category(Int64)
}

private struct NetWorthBody: View {
    let database: SDEDatabase

    @Environment(AccountStore.self) private var accounts
    @Environment(MarketSheet.self) private var market

    var body: some View {
        if let account = accounts.currentAccount, let sheet = accounts.currentSheet,
           let assets = accounts.currentAssets, let orders = accounts.currentOrders {
            NetWorthScreen(model: NetWorthModel(characterSheet: sheet, assets: assets, orders: orders, market: market,
                                                hasWalletScope: account.hasScope(SSOConfiguration.Scope.characterWallet),
                                                database: database),
                           database: database)
                // Another character gets its own model.
                .id(ObjectIdentifier(sheet))
        }
    }
}

private struct NetWorthScreen: View {
    let database: SDEDatabase
    @State private var model: NetWorthModel

    init(model: NetWorthModel, database: SDEDatabase) {
        self.database = database
        _model = State(initialValue: model)
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            NetWorthList(model: model, now: context.date)
        }
        .task { await model.ensureFresh() }
        .task(id: model.valuationKey) { await model.revalueIfNeeded() }
        .refreshableCommand { await model.refresh() }
        .navigationDestination(for: NetWorthRoute.self) { route in
            switch route {
            case let .category(id):
                NetWorthCategoryView(model: model, categoryID: id)
                    .liteDatabase(database.database)
            }
        }
    }
}

// MARK: - Text

enum NetWorthText {
    static func title(_ part: NetWorthModel.Part) -> String {
        switch part {
        case .wallet: String(localized: "ISK", comment: "Net worth part: the wallet balance.")
        case .assets: String(localized: "Assets")
        case .orders: String(localized: "Orders", comment: "Net worth part: open market orders.")
        case .implants: String(localized: "Implants")
        }
    }

    static func color(_ part: NetWorthModel.Part) -> Color {
        .hudSeries(part.rawValue)
    }

    static func title(_ category: AssetValuation.CategoryValue) -> String {
        switch category.categoryID {
        case AssetValuation.unknownCategoryID: String(localized: "Other")
        case AssetCategory.ship: String(localized: "Ships", comment: "Section of assets: ships.")
        default: AssetSection.categoryTitle(category.categoryID) ?? category.title
        }
    }

    static func isk(_ value: Double) -> String {
        "\(ISK.compact(value)) ISK"
    }

    static func share(_ value: Double, of total: Double) -> Double {
        total > 0 ? value / total : 0
    }

    static func percent(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(0)))
    }
}

// MARK: - List

private struct NetWorthList: View {
    let model: NetWorthModel
    let now: Date

    var body: some View {
        let total = model.total
        HUDList {
            Section {
                NetWorthHeader(model: model, total: total, now: now)
                    .hudBareRow()
            }

            partSection(.wallet, total: total, grantMessage: Text("Sign in again to include your wallet balance")) {
                NavigationLink(value: MainMenuSection.wallet) {
                    HUDLinkRowLabel(systemImage: MainMenuSection.wallet.systemImage, title: Text("Wallet"),
                                    value: Text(verbatim: NetWorthText.isk(model.walletBalance ?? 0)))
                }
                .hudRowButton()
            }

            assetsSection(total: total)

            partSection(.orders, total: total, grantMessage: Text("Sign in again to include your market orders")) {
                if let summary = model.ordersSummary {
                    NavigationLink(value: MainMenuSection.marketOrders) {
                        HUDLinkRowLabel(systemImage: "arrow.up.forward", title: Text("Sell Orders"),
                                        subtitle: Text("\(summary.sellCount) orders · at your price"),
                                        value: Text(verbatim: NetWorthText.isk(summary.sellTotal)))
                    }
                    .hudRowButton(.subtitled)
                    NavigationLink(value: MainMenuSection.marketOrders) {
                        HUDLinkRowLabel(systemImage: "arrow.down.backward", title: Text("Buy Order Escrow"),
                                        subtitle: Text("\(summary.buyCount) orders"),
                                        value: Text(verbatim: NetWorthText.isk(summary.escrow)))
                    }
                    .hudRowButton(.subtitled)
                }
            }

            partSection(.implants, total: total, grantMessage: nil) {
                if let implants = model.implants {
                    HUDIconRow(systemImage: "person.crop.circle", title: Text("Active Clone"),
                               subtitle: Text("\(implants.activeCount) implants")) {
                        value(implants.active)
                    }
                    HUDIconRow(systemImage: "person.2.crop.square.stack", title: Text("Jump Clones"),
                               subtitle: Text("\(implants.jumpCloneCount) clones · \(implants.jumpCloneImplantCount) implants")) {
                        value(implants.jumpClones)
                    }
                }
            }

            Section {
                HUDFootnote("Not included: corporation assets, the PLEX vault, items in contracts and in industry jobs. Assets and implants are valued at CCP's average market prices; sell orders at your own price.")
                    .hudBareRow()
            }
        }
    }

    private func value(_ isk: Double) -> some View {
        Text(verbatim: NetWorthText.isk(isk))
            .font(HUDFont.mono(12, weight: .regular, relativeTo: .caption))
            .foregroundStyle(Color.hudInkMuted)
            .lineLimit(1)
    }

    private func header(_ part: NetWorthModel.Part, total: Double) -> some View {
        HUDSectionHeader(Text(verbatim: NetWorthText.title(part))) {
            if model.state(of: part).isLoaded, let value = model.value(of: part) {
                Text(verbatim: "\(NetWorthText.isk(value)) · \(NetWorthText.percent(NetWorthText.share(value, of: total)))")
            }
        }
    }

    /// A part's card once it is in; its loading, failure or missing permission otherwise.
    private func partSection<Rows: View>(_ part: NetWorthModel.Part, total: Double, grantMessage: Text?,
                                         @ViewBuilder rows: () -> Rows) -> some View {
        HUDListSection {
            switch model.state(of: part) {
            case .loaded:
                rows()
            case .missingScope:
                HUDGrantAccessRow(message: grantMessage ?? Text("Sign in again to include this part"))
                    .hudBareRow()
            case let .failed(error):
                failedPanel(error)
            case .loading:
                NetWorthLoadingPanel(title: Text("Loading"), fraction: nil)
                    .hudBareRow()
            }
        } header: {
            header(part, total: total)
        }
    }

    private func failedPanel(_ error: any Error) -> some View {
        HUDEmptyPanel(title: Text("Unavailable"), message: Text(error.localizedDescription)) {
            Button("Retry") { Task { await model.refresh() } }
                .hudProminentButton()
        }
        .hudBareRow()
    }

    // MARK: Assets

    private func assetsSection(total: Double) -> some View {
        HUDListSection {
            switch model.state(of: .assets) {
            case .loaded:
                if let valuation = model.valuation {
                    assetRows(valuation)
                }
            case .missingScope:
                HUDGrantAccessRow(message: Text("Sign in again to include your assets"))
                    .hudBareRow()
            case let .failed(error):
                failedPanel(error)
            case .loading:
                assetsLoading
                    .hudBareRow()
            }
        } header: {
            header(.assets, total: total)
        } footer: {
            if let valuation = model.valuation, model.state(of: .assets).isLoaded {
                HUDFootnote(assetsFootnote(valuation))
            }
        }
    }

    @ViewBuilder
    private func assetRows(_ valuation: AssetValuation) -> some View {
        let slices = valuation.folded()
        if slices.isEmpty {
            HUDEmptyPanel(title: Text("No Priced Assets"),
                          message: Text("Nothing this character owns has an average market price."))
                .hudBareRow()
        } else {
            HUDPanel {
                HStack(spacing: 20) {
                    HUDShareRing(slices: slices.enumerated().map { offset, slice in
                        HUDShareSlice(id: offset, title: Text(verbatim: title(of: slice)), value: slice.value,
                                           color: color(of: slice, at: offset))
                    }, size: 88)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: NetWorthText.isk(valuation.total))
                            .font(.hudFigure)
                            .foregroundStyle(Color.hudInk)
                        Text("\(valuation.categories.count) categories · \(valuation.categories.reduce(0) { $0 + $1.types.count }) types")
                            .font(.hudCaption)
                            .foregroundStyle(Color.hudInkMuted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(HUDMetrics.gutter)
            }
            .hudLeadingBlock()
            ForEach(Array(slices.enumerated()), id: \.offset) { offset, slice in
                assetRow(slice, at: offset, total: valuation.total)
            }
        }
    }

    @ViewBuilder
    private func assetRow(_ slice: AssetValuation.Slice, at offset: Int, total: Double) -> some View {
        let share = NetWorthText.share(slice.value, of: total)
        let value = Text(verbatim: NetWorthText.isk(slice.value))
        switch slice {
        case let .category(category):
            NavigationLink(value: NetWorthRoute.category(category.categoryID)) {
                HUDShareRow(title: Text(verbatim: NetWorthText.title(category)),
                            subtitle: Text("\(category.types.count) types"),
                            value: value, share: share, color: color(of: slice, at: offset), showsChevron: true)
            }
            .hudRowButton(HUDShareRow<HUDShareSwatch>.rowStyle)
        case let .other(count, _):
            HUDShareRow(title: Text("Other"), subtitle: Text("\(count) categories"),
                        value: value, share: share, color: .hudSeriesOther)
        }
    }

    private func title(of slice: AssetValuation.Slice) -> String {
        switch slice {
        case let .category(category): NetWorthText.title(category)
        case .other: String(localized: "Other")
        }
    }

    private func color(of slice: AssetValuation.Slice, at offset: Int) -> Color {
        if case .other = slice { return .hudSeriesOther }
        return .hudSeries(offset)
    }

    private func assetsFootnote(_ valuation: AssetValuation) -> Text {
        let unpriced = valuation.unpricedTypeIDs.count
        return unpriced > 0
            ? Text("\(unpriced) item types have no average price and are not counted. Blueprint copies count as 0 ISK. Tap a category for its items.")
            : Text("Blueprint copies count as 0 ISK. Tap a category for its items.")
    }

    @ViewBuilder
    private var assetsLoading: some View {
        let assets = model.assets
        if assets.value == nil, let progress = assets.progress, progress.phase == .pages,
           let pageCount = progress.pageCount {
            NetWorthLoadingPanel(title: Text("Loading assets · page \(progress.pagesLoaded) of \(pageCount)"),
                                 fraction: progress.fraction)
        } else if assets.value == nil {
            NetWorthLoadingPanel(title: Text("Loading assets"), fraction: assets.progress?.fraction)
        } else if model.prices == nil {
            NetWorthLoadingPanel(title: Text("Loading average market prices"), fraction: nil)
        } else {
            NetWorthLoadingPanel(title: Text("Valuing assets"), fraction: nil)
        }
    }
}

/// A part on its way: what is loading, with a bar when the fraction is known.
private struct NetWorthLoadingPanel: View {
    let title: Text
    let fraction: Double?

    var body: some View {
        HUDPanel {
            VStack(alignment: .leading, spacing: 10) {
                title
                    .font(.hudLabel)
                    .tracking(1)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.hudInkMuted)
                    .lineLimit(1)
                if let fraction {
                    ProgressView(value: fraction)
                        .tint(Color.hudAccent)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(HUDMetrics.gutter)
        }
    }
}

// MARK: - Header

/// The total, how it is estimated, how fresh it is, and the donut of the parts.
private struct NetWorthHeader: View {
    let model: NetWorthModel
    let total: Double
    let now: Date

    var body: some View {
        let isComplete = model.isComplete
        VStack(alignment: .leading, spacing: HUDMetrics.headerSpacing) {
            HUDPanel {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Net Worth")
                        Spacer(minLength: 8)
                        if !isComplete {
                            Text("Incomplete")
                                .foregroundStyle(Color.hudWarn)
                        }
                    }
                    .font(.hudMicro)
                    .tracking(1.5)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.hudInkMuted)
                    .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: total.formatted(.number.precision(.fractionLength(0))))
                            .font(.hudFigureXL)
                            .foregroundStyle(isComplete ? Color.hudAccent : Color.hudInkBodyMuted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(verbatim: "ISK")
                            .font(.hudCaption)
                            .foregroundStyle(Color.hudInkMuted)
                    }
                    Text("Est. ISK · Average market prices")
                        .font(.hudCaption)
                        .foregroundStyle(Color.hudInkBodyMuted)
                }
                .padding(.horizontal, HUDMetrics.gutter)
                .padding(.top, 14)
                HStack(spacing: 20) {
                    HUDShareRing(slices: slices, size: 112) {
                        Text(verbatim: ISK.compact(total))
                            .font(.hudFigure)
                            .foregroundStyle(Color.hudInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    HUDChartLegend(items: legend, axis: .vertical)
                }
                .padding(HUDMetrics.gutter)
            }
            HUDFreshnessChip(fetchedAt: model.fetchedAt, now: now, isLoading: model.isRefreshing)
        }
    }

    private var slices: [HUDShareSlice] {
        NetWorthModel.Part.allCases.compactMap { part in
            guard let value = model.value(of: part) else { return nil }
            return .init(id: part.rawValue, title: Text(verbatim: NetWorthText.title(part)), value: value,
                         color: NetWorthText.color(part), isPending: !model.state(of: part).isLoaded)
        }
    }

    private var legend: [HUDChartLegend.Item] {
        NetWorthModel.Part.allCases.map { part in
            let title = NetWorthText.title(part)
            if model.state(of: part).isLoaded, let value = model.value(of: part) {
                return .init(id: part.rawValue, swatch: .block(NetWorthText.color(part)),
                             text: Text(verbatim: "\(title) \(NetWorthText.percent(NetWorthText.share(value, of: total)))"))
            }
            return .init(id: part.rawValue, swatch: .hatch, text: Text(verbatim: "\(title) —"))
        }
    }
}
