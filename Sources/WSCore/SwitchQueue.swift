/// A step on the workspace grid.
public enum Direction: String, CaseIterable {
    case left, right, up, down
}

/// Where a switch is asked to go.
public enum SwitchTarget: Equatable {
    case step(Direction)
    /// Zero-based, as Rift counts.
    case workspace(Int)

    /// `left|right|up|down`, or `goto` and a number from 1, as shown in the bar.
    public init?(arguments: [String]) {
        if arguments.count == 1, let direction = Direction(rawValue: arguments[0]) {
            self = .step(direction)
        } else if arguments.count == 2, arguments[0] == "goto", let number = Int(arguments[1]), number >= 1 {
            self = .workspace(number - 1)
        } else {
            return nil
        }
    }
}

extension Grid {
    /// The side `to` lies on, by the longer way; sideways if both are equal.
    public func direction(from: Int, to: Int) -> Direction {
        let dx = to % cols - from % cols, dy = to / cols - from / cols
        return abs(dx) >= abs(dy) ? (dx < 0 ? .left : .right) : (dy < 0 ? .up : .down)
    }

    /// The workspace one step away, or nil at the edge. Left and right never wrap rows;
    /// `count` is how many workspaces exist, which may not fill the grid.
    public func neighbor(of index: Int, _ direction: Direction, count: Int) -> Int? {
        let next: Int
        switch direction {
        case .left: guard index % cols > 0 else { return nil }; next = index - 1
        case .right: guard index % cols < cols - 1 else { return nil }; next = index + 1
        case .up: next = index - cols
        case .down: next = index + cols
        }
        return next >= 0 && next < min(count, cols * rows) ? next : nil
    }
}

/// What to ask Rift for while key presses outrun it: one switch at a time, and only the
/// newest destination is kept waiting. Presses in between move the target, not the queue.
public struct SwitchQueue {
    /// Where Rift is, as far as finished switches tell.
    public private(set) var active: Int
    /// The switch Rift is working on.
    public private(set) var sending: Int?
    /// The newest destination not yet sent.
    public private(set) var wanted: Int?

    public init(active: Int) { self.active = active }

    /// Where the presses so far lead; the next one steps from here.
    public var head: Int { wanted ?? sending ?? active }

    /// Returns the step this press makes, or nil at the edge of the grid.
    public mutating func press(_ direction: Direction, grid: Grid, count: Int) -> (from: Int, to: Int)? {
        let from = head
        guard let to = grid.neighbor(of: from, direction, count: count) else { return nil }
        wanted = to
        return (from, to)
    }

    /// Goes straight to a workspace, however far. Nil if the presses already lead there.
    public mutating func jump(to target: Int) -> (from: Int, to: Int)? {
        let from = head
        guard target != from else { return nil }
        wanted = target
        return (from, target)
    }

    /// The switch to send now, once nothing is in flight. Nil when there is nothing to do,
    /// including when the presses have led back to where Rift already is.
    public mutating func take() -> Int? {
        guard sending == nil, let next = wanted else { return nil }
        wanted = nil
        guard next != active else { return nil }
        sending = next
        return next
    }

    /// Rift answered. After a failure the remaining presses are dropped too.
    public mutating func finish(success: Bool) {
        if success, let sending { active = sending }
        else { wanted = nil }
        sending = nil
    }
}
