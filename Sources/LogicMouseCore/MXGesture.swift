/// 从按住手势键期间的移动判断方向。每次按住只识别一个手势。
public struct GestureTracker: Sendable {
    private var x = 0
    private var y = 0
    public private(set) var isFinished = false

    public init() {}

    /// 累计移动达到 `distance` 时返回手势。左右和上下差不多时先不判断，等方向明确。
    public mutating func move(dx: Int, dy: Int, distance: Int) -> MXButton? {
        guard !isFinished else { return nil }
        x += dx
        y += dy
        let (long, short) = (max(abs(x), abs(y)), min(abs(x), abs(y)))
        guard long >= distance, long * 2 >= short * 3 else { return nil }
        isFinished = true
        return abs(x) > abs(y) ? (x > 0 ? .gestureRight : .gestureLeft) : (y > 0 ? .gestureDown : .gestureUp)
    }
}

/// 把拇指滚轮的连续转动分成一格一格的动作。
public struct WheelStepper: Sendable {
    /// 接管后每圈上报 120。
    public static let step = 10
    private var rest = 0

    public init() {}

    /// 返回这次转过的格数，符号表示方向。换方向时重新累计。
    public mutating func turn(_ delta: Int) -> Int {
        if (rest > 0) != (delta > 0) { rest = 0 }
        rest += delta
        let steps = rest / Self.step
        rest %= Self.step
        return steps
    }
}
