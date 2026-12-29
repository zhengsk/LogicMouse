/// 识别单独按一下修饰键（中间没有按别的键）。
public struct ModifierTapDetector: Sendable {
    /// 按住超过这个时间（秒）就不算“按一下”。
    public static let maximumDuration = 0.4
    private var tapped: KeyModifiers = []
    private var start = 0.0
    private var isClean = true

    public init() {}

    /// 按住的修饰键有变化时调用。全部松开且符合条件时，返回刚才按过的修饰键。
    public mutating func change(to held: KeyModifiers, at time: Double) -> KeyModifiers? {
        guard held.isEmpty else {
            if tapped.isEmpty { (start, isClean) = (time, true) }
            tapped.formUnion(held)
            return nil
        }
        defer { tapped = [] }
        return !tapped.isEmpty && isClean && time - start <= Self.maximumDuration ? tapped : nil
    }

    /// 按了普通键，这次修饰键就属于组合键。
    public mutating func keyPressed() { isClean = false }
}

/// 识别连续两次按同样的修饰键。
public struct DoubleTapDetector: Sendable {
    /// 两次之间最多相隔的时间（秒）。
    public static let maximumInterval = 0.5
    private var last: (modifiers: KeyModifiers, time: Double)?

    public init() {}

    public mutating func tap(_ modifiers: KeyModifiers, at time: Double) -> Bool {
        if let last, last.modifiers == modifiers, time - last.time <= Self.maximumInterval {
            self.last = nil
            return true
        }
        last = (modifiers, time)
        return false
    }
}
