import Charts
import SwiftUI

extension Color {
    /// The categorical series colours, in order; a chart with more series folds the rest into
    /// `hudSeriesOther`.
    static let hudSeries: [Color] = [.hudSeries1, .hudSeries2, .hudSeries3, .hudSeries4, .hudSeries5, .hudSeries6]

    /// The series colour at `index`, `hudSeriesOther` past the palette.
    static func hudSeries(_ index: Int) -> Color {
        hudSeries.indices.contains(index) ? hudSeries[index] : .hudSeriesOther
    }
}

/// One sector of a `HUDShareRing`.
struct HUDShareSlice: Identifiable {
    var id: Int
    /// Read by VoiceOver with the slice's share.
    var title: Text
    var value: Double
    var color: Color
    /// Drawn faded: the figure is stale or partial.
    var isPending = false
}

/// A donut of shares: one sector per slice in its colour, an optional label in the hole. With
/// nothing to show it draws an empty `line` ring.
struct HUDShareRing<Center: View>: View {
    let slices: [HUDShareSlice]
    var size: CGFloat = 120
    /// The hole, as a fraction of the radius.
    var innerRatio: CGFloat = 0.66
    @ViewBuilder var center: Center

    var body: some View {
        let shown = slices.filter { $0.value > 0 }
        let total = shown.reduce(0) { $0 + $1.value }
        ZStack {
            Chart {
                if total > 0 {
                    ForEach(shown) { slice in
                        SectorMark(angle: .value("Value", slice.value),
                                   innerRadius: .ratio(innerRatio),
                                   angularInset: shown.count > 1 ? 1 : 0)
                            .cornerRadius(2)
                            .foregroundStyle(slice.isPending ? slice.color.opacity(0.35) : slice.color)
                            .accessibilityLabel(slice.title)
                            .accessibilityValue(Text((slice.value / total).formatted(.percent.precision(.fractionLength(0)))))
                    }
                } else {
                    SectorMark(angle: .value("Value", 1), innerRadius: .ratio(innerRatio))
                        .foregroundStyle(Color.hudLine)
                        .accessibilityHidden(true)
                }
            }
            .chartLegend(.hidden)
            center
                .frame(width: size * innerRatio * 0.9)
        }
        .frame(width: size, height: size)
    }
}

extension HUDShareRing where Center == EmptyView {
    init(slices: [HUDShareSlice], size: CGFloat = 120, innerRatio: CGFloat = 0.66) {
        self.init(slices: slices, size: size, innerRatio: innerRatio) { EmptyView() }
    }
}

#Preview("Share ring") {
    HUDList {
        Section {
            HUDPanel {
                HStack(spacing: 20) {
                    HUDShareRing(slices: [
                        HUDShareSlice(id: 0, title: Text(verbatim: "ISK"), value: 1.2e9, color: .hudSeries(0)),
                        .init(id: 1, title: Text(verbatim: "Assets"), value: 4.8e9, color: .hudSeries(1)),
                        .init(id: 2, title: Text(verbatim: "Orders"), value: 0.6e9, color: .hudSeries(2)),
                        .init(id: 3, title: Text(verbatim: "Implants"), value: 0.4e9, color: .hudSeries(3), isPending: true),
                    ]) {
                        Text(verbatim: "7.00B")
                            .font(.hudFigure)
                            .foregroundStyle(Color.hudInk)
                            .minimumScaleFactor(0.6)
                    }
                    HUDShareRing(slices: (0..<7).map {
                        HUDShareSlice(id: $0, title: Text(verbatim: "Series \($0)"), value: Double(10 - $0), color: .hudSeries($0))
                    }, size: 80)
                    HUDShareRing(slices: [], size: 80)
                }
                .padding(HUDMetrics.gutter)
            }
            .hudBareRow()
        }
    }
}
