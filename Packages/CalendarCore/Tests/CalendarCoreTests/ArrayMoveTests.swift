import Foundation
import Testing
@testable import CalendarCore

struct ArrayMoveTests {
    @Test(arguments: [
        (IndexSet([2]), 0, ["c", "a", "b", "d"]),      // last-but-one to the top
        (IndexSet([0]), 4, ["b", "c", "d", "a"]),      // top to the end
        (IndexSet([0]), 2, ["b", "a", "c", "d"]),      // down one
        (IndexSet([0, 2]), 4, ["b", "d", "a", "c"]),   // two at once keep their order
        (IndexSet([1]), 1, ["a", "b", "c", "d"]),      // onto itself
    ])
    func movesLikeSwiftUIOnMove(offsets: IndexSet, destination: Int, expected: [String]) {
        var items = ["a", "b", "c", "d"]
        items.moveElements(fromOffsets: offsets, toOffset: destination)
        #expect(items == expected)
    }
}
