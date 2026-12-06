import Foundation

/// Windows 7's Superbar (Lastenheft 38): one place per program, holding its pin and all its
/// windows. Pins come first in pin order, then running programs in the order they first
/// appeared, so a second window never moves its program.
enum Superbar {
    struct Group<T> {
        let bundleID: String
        let pinned: Bool
        let items: [T]
    }

    /// `previous` is the last call's order (its groups' bundle IDs); a program it knows keeps its place.
    static func groups<T>(pins: [String], items: [T], key: (T) -> String, previous: [String]) -> [Group<T>] {
        var byKey: [String: [T]] = [:]
        var seen: [String] = []
        for item in items {
            let k = key(item)
            if byKey[k] == nil { seen.append(k) }
            byKey[k, default: []].append(item)
        }
        var pinOrder: [String] = []
        for p in pins where !pinOrder.contains(p) { pinOrder.append(p) }
        let rank = Dictionary(previous.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let running = seen.filter { !pinOrder.contains($0) }
            .enumerated()
            .sorted { (rank[$0.element] ?? Int.max, $0.offset) < (rank[$1.element] ?? Int.max, $1.offset) }
            .map(\.element)
        return pinOrder.map { Group(bundleID: $0, pinned: true, items: byKey[$0] ?? []) }
            + running.map { Group(bundleID: $0, pinned: false, items: byKey[$0] ?? []) }
    }
}
