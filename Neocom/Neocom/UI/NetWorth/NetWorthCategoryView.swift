import AssetsKit
import SDEKit
import SwiftUI

/// One asset category of the net worth: its types by value, the largest of them in a donut.
/// A type opens its Database page.
struct NetWorthCategoryView: View {
    let model: NetWorthModel
    let categoryID: Int64

    var body: some View {
        Group {
            if let category = model.category(categoryID) {
                NetWorthCategoryList(model: model, category: category)
            } else if model.valuation == nil {
                ProgressView()
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("Nothing Left", systemImage: "shippingbox",
                                       description: Text("This category no longer holds anything with a price."))
            }
        }
        .hudScreen()
        .navigationTitle(model.category(categoryID).map(NetWorthText.title) ?? "")
        .navigationBarTitleDisplayMode(.inline)
        // A covered root has its tasks cancelled; a refresh that lands here is valued here.
        .task(id: model.valuationKey) { await model.revalueIfNeeded() }
    }
}

private struct NetWorthCategoryList: View {
    let model: NetWorthModel
    let category: AssetValuation.CategoryValue

    var body: some View {
        let slices = category.folded()
        let colors = Dictionary(uniqueKeysWithValues: slices.enumerated().compactMap { offset, slice in
            if case let .type(type) = slice { (type.typeID, Color.hudSeries(offset)) } else { nil }
        })
        HUDList {
            Section {
                HUDPanel {
                    HStack(spacing: 20) {
                        HUDShareRing(slices: slices.enumerated().map { offset, slice in
                            HUDShareSlice(id: offset, title: Text(verbatim: title(of: slice)), value: slice.value,
                                          color: color(of: slice, at: offset))
                        }, size: 112) {
                            Text(verbatim: ISK.compact(category.value))
                                .font(.hudFigure)
                                .foregroundStyle(Color.hudInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        HUDChartLegend(items: slices.enumerated().map { offset, slice in
                            .init(id: offset, swatch: .block(color(of: slice, at: offset)),
                                  text: Text(verbatim: "\(NetWorthText.percent(NetWorthText.share(slice.value, of: category.value))) \(title(of: slice))"))
                        }, axis: .vertical)
                    }
                    .padding(HUDMetrics.gutter)
                }
                .hudBareRow()
            }

            HUDListSection(category.types, id: \.typeID, row: { type in
                NavigationLink(value: DatabaseRoute.type(TypeID(rawValue: UInt32(clamping: type.typeID)))) {
                    HUDShareRow(title: Text(verbatim: model.typeName(type.typeID)),
                                subtitle: Text(verbatim: "×\(AssetsFormat.quantity(type.quantity))"),
                                value: Text(verbatim: NetWorthText.isk(type.value)),
                                share: NetWorthText.share(type.value, of: category.value),
                                color: colors[type.typeID] ?? .hudSeriesOther, showsChevron: true) {
                        HUDItemIcon(typeID: TypeID(rawValue: UInt32(clamping: type.typeID)), size: 32)
                    }
                }
                .hudRowButton(HUDShareRow<HUDItemIcon>.rowStyle)
            }, header: {
                HUDSectionHeader(Text("Types · \(category.types.count)")) {
                    Text(verbatim: NetWorthText.isk(category.value))
                }
            })

            Section {
                HUDFootnote("Quantity × CCP's average market price, across every hangar, ship and container. Tap a type for its details.")
                    .hudBareRow()
            }
        }
    }

    private func title(of slice: AssetValuation.CategoryValue.Slice) -> String {
        switch slice {
        case let .type(type): model.typeName(type.typeID)
        case let .other(count, _): String(localized: "Other · \(count)")
        }
    }

    private func color(of slice: AssetValuation.CategoryValue.Slice, at offset: Int) -> Color {
        if case .other = slice { return .hudSeriesOther }
        return .hudSeries(offset)
    }
}
