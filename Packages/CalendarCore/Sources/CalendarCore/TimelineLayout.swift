import Foundation

/// Places overlapping timed events side by side in a day column, like most calendar apps:
/// events that overlap (directly or through a chain) form a cluster; each gets the leftmost
/// free column, and every event in a cluster is as wide as 1 / (columns in that cluster).
public enum TimelineLayout {
    public struct Slot: Hashable, Sendable {
        public var column: Int
        public var columnCount: Int
    }

    /// - Parameters:
    ///   - items: start/end pairs; zero-length items count as `minimumLength` long, so they don't
    ///     draw on top of each other.
    /// - Returns: one slot per item, in the same order.
    public static func slots(for items: [(start: Date, end: Date)], minimumLength: TimeInterval = 15 * 60) -> [Slot] {
        let order = items.indices.sorted {
            (items[$0].start, -items[$0].end.timeIntervalSince1970) < (items[$1].start, -items[$1].end.timeIntervalSince1970)
        }
        var slots = Array(repeating: Slot(column: 0, columnCount: 1), count: items.count)
        var columnEnds: [Date] = []      // per column, end of its last item in the current cluster
        var cluster: [Int] = []
        var clusterEnd = Date.distantPast

        func closeCluster() {
            for index in cluster { slots[index].columnCount = columnEnds.count }
            cluster = []
            columnEnds = []
        }

        for index in order {
            let start = items[index].start
            let end = max(items[index].end, start.addingTimeInterval(minimumLength))
            if start >= clusterEnd { closeCluster() }
            if let free = columnEnds.firstIndex(where: { $0 <= start }) {
                columnEnds[free] = end
                slots[index].column = free
            } else {
                columnEnds.append(end)
                slots[index].column = columnEnds.count - 1
            }
            cluster.append(index)
            clusterEnd = max(clusterEnd, end)
        }
        closeCluster()
        return slots
    }
}
