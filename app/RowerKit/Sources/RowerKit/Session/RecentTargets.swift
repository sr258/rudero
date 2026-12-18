/// The targets started most recently (UC-06 AC4): newest first, distinct, at most 3.
public struct RecentTargets: Codable, Equatable, Sendable {
    public static let limit = 3

    public private(set) var items: [SessionTarget]

    public init(items: [SessionTarget] = []) {
        var recents = RecentTargets(unchecked: [])
        for target in items.reversed() { recents.add(target) }
        self = recents
    }

    private init(unchecked items: [SessionTarget]) { self.items = items }

    /// Stored data is normalized like `init(items:)` (distinct, at most 3).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(items: try container.decode([SessionTarget].self, forKey: .items))
    }

    /// Moves `target` to the front; a target already in the list is not duplicated.
    /// Interval workouts and programs are not recent targets (UC-06 AC4) and are ignored.
    public mutating func add(_ target: SessionTarget) {
        switch target {
        case .intervals, .program: return
        default: break
        }
        items.removeAll { $0 == target }
        items.insert(target, at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
    }

    /// Removes `target` from the list (I-22); the others keep their order, an absent target is ignored.
    public mutating func remove(_ target: SessionTarget) {
        items.removeAll { $0 == target }
    }
}
