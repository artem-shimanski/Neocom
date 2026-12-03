import SDEKit
import SwiftUI

/// A row of a share breakdown: a leading mark (a swatch in the series colour, or an icon), the
/// title with an optional mono subtitle, the value, and a thin bar of the share with the
/// percentage. Carries `hudRow`; a link around it takes `hudRowButton(HUDShareRow.rowStyle)`.
struct HUDShareRow<Leading: View>: View {
    static var rowStyle: HUDRowStyle { HUDRowStyle(minHeight: 60, verticalPadding: 10) }

    let title: Text
    var subtitle: Text?
    let value: Text
    /// 0...1 of the whole the breakdown adds up to.
    let share: Double
    let color: Color
    var showsChevron = false
    @ViewBuilder var leading: Leading

    var body: some View {
        HStack(spacing: 12) {
            leading
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        title
                            .font(.hudBody)
                            .foregroundStyle(Color.hudInk)
                            .lineLimit(1)
                        if let subtitle {
                            subtitle
                                .font(HUDFont.mono(11, weight: .regular, relativeTo: .caption))
                                .foregroundStyle(Color.hudInkMuted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    value
                        .font(HUDFont.mono(14, weight: .semibold, relativeTo: .subheadline))
                        .foregroundStyle(Color.hudInk)
                        .lineLimit(1)
                        .fixedSize()
                }
                HUDOrderFillBar(fraction: share > 0 ? max(share, 0.015) : 0, tint: color,
                                caption: Text(verbatim: share.formatted(.percent.precision(.fractionLength(share < 0.01 && share > 0 ? 1 : 0)))))
            }
            if showsChevron {
                HUDChevron()
            }
        }
        .accessibilityElement(children: .combine)
        .hudRow(Self.rowStyle)
    }
}

extension HUDShareRow where Leading == HUDShareSwatch {
    /// A row led by a swatch in `color`, matching its slice of a `HUDShareRing`.
    init(title: Text, subtitle: Text? = nil, value: Text, share: Double, color: Color, showsChevron: Bool = false) {
        self.init(title: title, subtitle: subtitle, value: value, share: share, color: color,
                  showsChevron: showsChevron) { HUDShareSwatch(color: color) }
    }
}

/// The square key of a series, as `HUDChartLegend` draws it.
struct HUDShareSwatch: View {
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .frame(width: 10, height: 10)
            .accessibilityHidden(true)
    }
}

#Preview("Share row") {
    HUDList {
        HUDListSection {
            HUDShareRow(title: Text(verbatim: "Ships"), subtitle: Text(verbatim: "14 types"),
                        value: Text(verbatim: "3.42B"), share: 0.62, color: .hudSeries(0), showsChevron: true)
            HUDShareRow(title: Text(verbatim: "Modules"), value: Text(verbatim: "1.10B"), share: 0.2,
                        color: .hudSeries(1), showsChevron: true)
            HUDShareRow(title: Text(verbatim: "Other · 9"), value: Text(verbatim: "12.4M"), share: 0.004,
                        color: .hudSeriesOther)
            HUDShareRow(title: Text(verbatim: "Vexor Navy Issue"), subtitle: Text(verbatim: "×2"),
                        value: Text(verbatim: "640M"), share: 0.31, color: .hudSeries(2), showsChevron: true) {
                HUDItemIcon(typeID: TypeID(rawValue: 17843), size: 32)
            }
        }
    }
}
