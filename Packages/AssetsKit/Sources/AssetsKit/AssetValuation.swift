import Foundation

/// The estimated value of a set of assets: quantity × average price, by category and type.
public struct AssetValuation: Sendable, Hashable {
    public struct TypeValue: Sendable, Hashable {
        public var typeID: Int64
        public var quantity: Int64
        public var value: Double

        public init(typeID: Int64, quantity: Int64, value: Double) {
            self.typeID = typeID
            self.quantity = quantity
            self.value = value
        }
    }

    public struct CategoryValue: Sendable, Hashable {
        /// `0` for types the static data does not know.
        public var categoryID: Int64
        public var title: String
        public var value: Double
        /// By value, descending.
        public var types: [TypeValue]

        public init(categoryID: Int64, title: String, value: Double, types: [TypeValue]) {
            self.categoryID = categoryID
            self.title = title
            self.value = value
            self.types = types
        }
    }

    /// One slice of a chart: a category, or what was folded together.
    public enum Slice: Sendable, Hashable {
        case category(CategoryValue)
        case other(count: Int, value: Double)

        public var value: Double {
            switch self {
            case .category(let category): category.value
            case .other(_, let value): value
            }
        }
    }

    public static let unknownCategoryID: Int64 = 0

    public var total: Double
    /// By value, descending; categories worth nothing are left out.
    public var categories: [CategoryValue]
    /// Types without a price.
    public var unpricedTypeIDs: Set<Int64>
    /// Types held as blueprint copies, which are not valued.
    public var blueprintCopyTypeIDs: Set<Int64>

    public init(total: Double = 0, categories: [CategoryValue] = [], unpricedTypeIDs: Set<Int64> = [],
                blueprintCopyTypeIDs: Set<Int64> = []) {
        self.total = total
        self.categories = categories
        self.unpricedTypeIDs = unpricedTypeIDs
        self.blueprintCopyTypeIDs = blueprintCopyTypeIDs
    }

    /// Values every record, including items fitted to ships or inside containers; offices are
    /// skipped and blueprint copies count as zero.
    public static func value(records: [AssetRecord],
                             category: (Int64) -> (id: Int64, name: String?)?,
                             prices: [Int64: Double]) -> AssetValuation {
        var unpriced: Set<Int64> = []
        var copies: Set<Int64> = []
        var perType: [Int64: (quantity: Int64, value: Double)] = [:]
        for record in records where !record.isOffice {
            if record.isBlueprintCopy {
                copies.insert(record.typeID)
                continue
            }
            guard let price = prices[record.typeID] else {
                unpriced.insert(record.typeID)
                continue
            }
            var entry = perType[record.typeID] ?? (0, 0)
            entry.quantity += record.quantity
            entry.value += Double(record.quantity) * price
            perType[record.typeID] = entry
        }

        var buckets: [Int64: (title: String, types: [TypeValue])] = [:]
        for (typeID, entry) in perType where entry.value > 0 {
            let info = category(typeID)
            let id = info?.id ?? unknownCategoryID
            let title = id == unknownCategoryID
                ? "Other"
                : AssetCategory.title(of: id) ?? info?.name ?? "Other"
            var bucket = buckets[id] ?? (title, [])
            bucket.types.append(TypeValue(typeID: typeID, quantity: entry.quantity, value: entry.value))
            buckets[id] = bucket
        }

        let categories = buckets.map { id, bucket in
            let types = bucket.types.sorted { ($0.value, $1.typeID) > ($1.value, $0.typeID) }
            return CategoryValue(categoryID: id, title: bucket.title, value: types.reduce(0) { $0 + $1.value },
                                 types: types)
        }
        .sorted { ($0.value, $1.categoryID) > ($1.value, $0.categoryID) }

        return AssetValuation(total: categories.reduce(0) { $0 + $1.value }, categories: categories,
                              unpricedTypeIDs: unpriced, blueprintCopyTypeIDs: copies)
    }

    /// At most `maxSlices` slices: categories under `minShare` of the total, and those that do
    /// not fit, become one `other` slice at the end. No such slice when nothing was merged.
    public func folded(maxSlices: Int = 6, minShare: Double = 0.02) -> [Slice] {
        Self.fold(categories, value: \.value, total: total, maxSlices: maxSlices, minShare: minShare,
                  kept: Slice.category, other: Slice.other)
    }

    /// Keeps the leading `items` (sorted by value, descending) at or above `minShare` of `total`;
    /// the rest becomes one `other` slice, so there are at most `maxSlices`.
    static func fold<Item, Result>(_ items: [Item], value: (Item) -> Double, total: Double,
                                   maxSlices: Int, minShare: Double,
                                   kept: (Item) -> Result, other: (Int, Double) -> Result) -> [Result] {
        guard total > 0, maxSlices > 0 else { return [] }
        let limit = items.count <= maxSlices ? items.count : maxSlices - 1
        var slices: [Result] = []
        var mergedCount = 0
        var mergedValue = 0.0
        for (offset, item) in items.enumerated() {
            if offset < limit, value(item) / total >= minShare {
                slices.append(kept(item))
            } else {
                mergedCount += 1
                mergedValue += value(item)
            }
        }
        if mergedCount > 0 { slices.append(other(mergedCount, mergedValue)) }
        return slices
    }
}

extension AssetValuation.CategoryValue {
    /// One slice of a category's chart: a type, or what was folded together.
    public enum Slice: Sendable, Hashable {
        case type(AssetValuation.TypeValue)
        case other(count: Int, value: Double)

        public var value: Double {
            switch self {
            case .type(let type): type.value
            case .other(_, let value): value
            }
        }
    }

    /// The category's types folded the way `AssetValuation.folded` folds categories.
    public func folded(maxSlices: Int = 6, minShare: Double = 0.02) -> [Slice] {
        AssetValuation.fold(types, value: \.value, total: value, maxSlices: maxSlices, minShare: minShare,
                            kept: Slice.type, other: Slice.other)
    }
}

extension AssetCategory {
    /// The plural section title of a listed category; Ships is titled too.
    static func title(of id: Int64) -> String? {
        if id == ship { return "Ships" }
        return sections.first { $0.id == id }?.title
    }
}
