/// Список пометок с отменой и возвратом.
struct Sketch {
    private(set) var items: [Annotation] = []
    private var past: [[Annotation]] = []
    private var future: [[Annotation]] = []

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    /// Изменение, которое можно отменить.
    mutating func edit(_ change: (inout [Annotation]) -> Void) {
        past.append(items)
        future = []
        change(&items)
    }

    /// Продолжение предыдущего изменения: перетаскивание, подбор толщины.
    mutating func adjust(_ change: (inout [Annotation]) -> Void) { change(&items) }

    mutating func undo() -> Bool {
        guard let last = past.popLast() else { return false }
        future.append(items)
        items = last
        return true
    }

    mutating func redo() -> Bool {
        guard let next = future.popLast() else { return false }
        past.append(items)
        items = next
        return true
    }
}
