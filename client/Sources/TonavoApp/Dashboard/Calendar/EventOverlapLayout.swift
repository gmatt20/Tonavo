import Foundation

/// Where one event sits among the events it overlaps in time: which column
/// it takes, and how many columns its cluster needs in total.
struct EventSlot: Equatable {
    let column: Int
    let columnCount: Int
}

/// Side-by-side layout for events that overlap, the way every calendar grid
/// does it: events that touch each other in time form a cluster, each takes
/// the first free column, and the cluster's width is split evenly between
/// the columns it needed. Intervals that merely touch don't overlap.
enum EventOverlapLayout {
    /// One slot per interval, in the same order as `intervals`.
    static func slots(for intervals: [Range<Date>]) -> [EventSlot] {
        var result = [EventSlot](repeating: EventSlot(column: 0, columnCount: 1), count: intervals.count)
        let order = intervals.indices.sorted {
            (intervals[$0].lowerBound, intervals[$1].upperBound) < (intervals[$1].lowerBound, intervals[$0].upperBound)
        }

        var cluster: [(index: Int, column: Int)] = []
        var columnEnds: [Date] = []
        var clusterEnd = Date.distantPast

        func flush() {
            for member in cluster {
                result[member.index] = EventSlot(column: member.column, columnCount: columnEnds.count)
            }
            cluster = []
            columnEnds = []
        }

        for index in order {
            let interval = intervals[index]
            if interval.lowerBound >= clusterEnd { flush() }
            let column = columnEnds.firstIndex { $0 <= interval.lowerBound } ?? columnEnds.count
            if column == columnEnds.count {
                columnEnds.append(interval.upperBound)
            } else {
                columnEnds[column] = interval.upperBound
            }
            cluster.append((index, column))
            clusterEnd = max(clusterEnd, interval.upperBound)
        }
        flush()
        return result
    }
}
