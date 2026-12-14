import Foundation

extension Array {
    /// Moves the elements at `offsets` so they sit before the element that was at
    /// `destination`, keeping their order: the same semantics as SwiftUI's `onMove`, for
    /// code that doesn't import SwiftUI.
    public mutating func moveElements(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        let moving = offsets.map { self[$0] }
        let insertAt = destination - offsets.count(in: 0..<destination)
        for index in offsets.reversed() { remove(at: index) }
        insert(contentsOf: moving, at: insertAt)
    }
}
