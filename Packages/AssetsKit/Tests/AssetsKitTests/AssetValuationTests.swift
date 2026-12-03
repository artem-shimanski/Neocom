import AssetsKit
import Foundation
import Testing

@Suite struct AssetValuationTests {
    static func record(_ item: Int64, type: Int64, quantity: Int64 = 1, flag: String = "Hangar",
                       copy: Bool = false) -> AssetRecord {
        AssetRecord(itemID: item, typeID: type, locationID: 60_000_004, locationFlag: flag,
                    locationType: "station", quantity: quantity, isSingleton: false, isBlueprintCopy: copy)
    }

    static let categories: [Int64: (id: Int64, name: String?)] = [
        1: (6, "Ship"), 2: (7, "Module"), 3: (9, "Blueprint"), 4: (99, "Gadget"),
    ]

    static func value(_ records: [AssetRecord], prices: [Int64: Double]) -> AssetValuation {
        AssetValuation.value(records: records, category: { categories[$0] }, prices: prices)
    }

    @Test func totalsAndTitles() {
        let result = Self.value([
            Self.record(1, type: 1, quantity: 2), Self.record(2, type: 2, quantity: 10, flag: "HiSlot0"),
            Self.record(3, type: 4),
        ], prices: [1: 100, 2: 5, 4: 7])
        #expect(result.total == 257)
        #expect(result.categories.map(\.title) == ["Ships", "Modules", "Gadget"])
        #expect(result.categories[0].types == [.init(typeID: 1, quantity: 2, value: 200)])
    }

    @Test func blueprintCopiesAreWorthNothing() {
        let result = Self.value([Self.record(1, type: 3, copy: true), Self.record(2, type: 3)],
                                prices: [3: 50])
        #expect(result.total == 50)
        #expect(result.blueprintCopyTypeIDs == [3])
        #expect(result.unpricedTypeIDs.isEmpty)
    }

    @Test func missingPrice() {
        let result = Self.value([Self.record(1, type: 1), Self.record(2, type: 2)], prices: [2: 3])
        #expect(result.unpricedTypeIDs == [1])
        #expect(result.categories.map(\.categoryID) == [7])
    }

    @Test func unknownCategoryGoesToOther() {
        let result = Self.value([Self.record(1, type: 42, quantity: 3)], prices: [42: 2])
        #expect(result.categories.map(\.categoryID) == [0])
        #expect(result.categories[0].title == "Other")
        #expect(result.total == 6)
    }

    @Test func officesAreSkippedAndZeroCategoriesDropped() {
        let result = Self.value([Self.record(1, type: 1, flag: "OfficeFolder"), Self.record(2, type: 2)],
                                prices: [1: 1000, 2: 0])
        #expect(result.total == 0)
        #expect(result.categories.isEmpty)
        #expect(result.folded().isEmpty)
    }

    @Test func typesAreSortedByValue() {
        let result = Self.value([Self.record(1, type: 2, quantity: 1), Self.record(2, type: 4, quantity: 1)],
                                prices: [2: 1, 4: 9])
        #expect(result.categories.map(\.value) == [9, 1])
        let same = AssetValuation.value(
            records: [Self.record(1, type: 2), Self.record(2, type: 4, quantity: 5)],
            category: { _ in (7, "Module") }, prices: [2: 3, 4: 1])
        #expect(same.categories[0].types.map(\.typeID) == [4, 2])
    }

    @Test func foldingMergesSmallAndOverflowing() {
        let categories = (1...8).map {
            AssetValuation.CategoryValue(categoryID: Int64($0), title: "C\($0)", value: Double(100 - $0 * 10), types: [])
        }
        let total = categories.reduce(0) { $0 + $1.value }
        let valuation = AssetValuation(total: total, categories: categories)
        let slices = valuation.folded(maxSlices: 4, minShare: 0)
        #expect(slices.count == 4)
        guard case .other(let count, let value) = slices[3] else { Issue.record("no other"); return }
        #expect(count == 5)
        #expect(value == categories[3...].reduce(0) { $0 + $1.value })

        let few = AssetValuation(total: 100, categories: [
            .init(categoryID: 1, title: "A", value: 99, types: []),
            .init(categoryID: 2, title: "B", value: 1, types: []),
        ])
        #expect(few.folded().count == 2)
        #expect(few.folded(minShare: 0.02).last == .other(count: 1, value: 1))
        #expect(few.folded(minShare: 0).count == 2)
    }

    @Test func foldingTypesOfACategory() {
        let types = [50.0, 30, 15, 4, 1].enumerated().map {
            AssetValuation.TypeValue(typeID: Int64($0.offset + 1), quantity: 1, value: $0.element)
        }
        let category = AssetValuation.CategoryValue(categoryID: 7, title: "Modules", value: 100, types: types)
        let slices = category.folded(maxSlices: 6, minShare: 0.05)
        #expect(slices.count == 4)
        #expect(slices.last == .other(count: 2, value: 5))
        #expect(category.folded(maxSlices: 2, minShare: 0).map(\.value) == [50, 50])
    }
}
