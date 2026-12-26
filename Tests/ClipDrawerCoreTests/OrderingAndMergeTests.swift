import XCTest
@testable import ClipDrawerCore

final class OrderingAndMergeTests: XCTestCase {
    /// The titles in order after a drop.
    private func drop(_ title: String, onto target: String?, in todos: [Todo]) -> String {
        func id(_ title: String) -> UUID { todos.first { $0.title == title }!.id }
        let changes = Ordering.changes(moving: id(title), onto: target.map(id), in: todos)
        return todos.map { todo in
            var todo = todo
            todo.order = changes[todo.id] ?? todo.order
            return todo
        }
        .sorted(by: Ordering.precedes).map(\.title).joined()
    }

    private func list(_ orders: [Double]) -> [Todo] {
        zip("abcd", orders).map { Todo(title: String($0), order: $1) }.sorted(by: Ordering.precedes)
    }

    func testEveryPlaceCanBeReached() {
        let todos = list([1, 2, 3, 4])
        XCTAssertEqual(drop("a", onto: "b", in: todos), "bacd")
        XCTAssertEqual(drop("a", onto: "d", in: todos), "bcda")
        XCTAssertEqual(drop("d", onto: "a", in: todos), "dabc")
        XCTAssertEqual(drop("c", onto: "b", in: todos), "acbd")
        XCTAssertEqual(drop("b", onto: nil, in: todos), "acdb")
    }

    func testDropLandsRightWhenOrdersAreEqual() {
        let todos = list([1, 1, 1, 1])
        let titles = todos.map(\.title)
        let moved = drop(titles[3], onto: titles[1], in: todos)
        XCTAssertEqual(moved, titles[0] + titles[3] + titles[1] + titles[2])
    }

    func testDroppingBetweenTheSameTwoForever() {
        var todos = list([1, 2, 3, 4])
        for _ in 0..<200 {
            let changes = Ordering.changes(moving: todos[3].id, onto: todos[1].id, in: todos)
            let expected = [todos[0], todos[3], todos[1], todos[2]].map(\.id)
            for index in todos.indices { todos[index].order = changes[todos[index].id] ?? todos[index].order }
            todos.sort(by: Ordering.precedes)
            XCTAssertEqual(todos.map(\.id), expected)
        }
    }

    func testMergingTwiceAddsNothingNew() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipdrawer-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = try DataFolder(root: dir.appendingPathComponent("old"))
        let new = try DataFolder(root: dir.appendingPathComponent("new"))
        for (folder, text) in [(old, "x"), (new, "y")] {
            try Data(text.utf8).write(to: folder.notes.url.appendingPathComponent("n.txt"))
            let nested = folder.notes.url.appendingPathComponent("nested")
            try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: nested.appendingPathComponent("inner.txt"))
        }
        try new.merge(from: old)
        try new.merge(from: old)
        XCTAssertEqual(new.notes.loadAll().map(\.text).sorted(), ["x", "y"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: new.notes.url.path).sorted(),
                       ["n 2.txt", "n.txt", "nested", "nested 2"])
    }
}
