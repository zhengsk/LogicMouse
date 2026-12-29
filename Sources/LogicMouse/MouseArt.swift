import LogicMouseCore
import SwiftUI

/// 一款鼠标的俯视图：外形、按键位置和标注的排列。
struct MouseArt {
    /// 示意图自身的坐标范围。
    static let size = CGSize(width: 100, height: 150)

    /// 按键编号及其区域。
    let spots: [Int: CGRect]
    /// 引线落点，错开排列以免互相交叉；没有列出的落在按键中心。
    var anchors: [Int: CGPoint] = [:]
    /// 标注从上到下的顺序。
    let leftOrder: [Int]
    let rightOrder: [Int]
    let shell: Path
    /// 外壳上的分缝。
    let seams: Path
}

extension MouseArt {
    static let mxMaster3 = MouseArt(
        spots: [
            Int(MXButton.middle.rawValue): CGRect(x: 53, y: 14, width: 8, height: 27),
            Int(MXButton.wheelMode.rawValue): CGRect(x: 53, y: 49, width: 8, height: 11),
            Int(MXButton.forward.rawValue): CGRect(x: 21, y: 66, width: 6, height: 15),
            Int(MXButton.back.rawValue): CGRect(x: 21, y: 83, width: 6, height: 15),
            Int(MXButton.gesture.rawValue): CGRect(x: 7, y: 100, width: 10, height: 15),
            Int(MXButton.thumbForward.rawValue): CGRect(x: 20, y: 47, width: 6, height: 7.5),
            Int(MXButton.thumbBackward.rawValue): CGRect(x: 20, y: 55.5, width: 6, height: 7.5),
        ],
        anchors: [Int(MXButton.back.rawValue): CGPoint(x: 24, y: 87)],
        leftOrder: [.thumbForward, .thumbBackward, .forward, .back, .gesture].map { (button: MXButton) in Int(button.rawValue) },
        rightOrder: [.middle, .wheelMode].map { (button: MXButton) in Int(button.rawValue) },
        shell: Path { p in
            // 左侧向外伸出的是拇指托。
            p.move(to: CGPoint(x: 40, y: 3))
            p.addCurve(to: CGPoint(x: 78, y: 5), control1: CGPoint(x: 52, y: 0), control2: CGPoint(x: 68, y: 0))
            p.addCurve(to: CGPoint(x: 94, y: 62), control1: CGPoint(x: 90, y: 14), control2: CGPoint(x: 92, y: 38))
            p.addCurve(to: CGPoint(x: 58, y: 148), control1: CGPoint(x: 99, y: 112), control2: CGPoint(x: 86, y: 148))
            p.addCurve(to: CGPoint(x: 9, y: 112), control1: CGPoint(x: 34, y: 148), control2: CGPoint(x: 18, y: 130))
            p.addCurve(to: CGPoint(x: 11, y: 64), control1: CGPoint(x: 0, y: 95), control2: CGPoint(x: 0, y: 74))
            p.addCurve(to: CGPoint(x: 40, y: 3), control1: CGPoint(x: 25, y: 48), control2: CGPoint(x: 24, y: 10))
            p.closeSubpath()
        },
        seams: Path { p in
            // 左右键之间和后沿、拇指托边线。
            p.move(to: CGPoint(x: 57, y: 2))
            p.addLine(to: CGPoint(x: 57, y: 12))
            p.move(to: CGPoint(x: 28, y: 58))
            p.addQuadCurve(to: CGPoint(x: 93, y: 58), control: CGPoint(x: 60, y: 74))
            p.move(to: CGPoint(x: 28, y: 44))
            p.addCurve(to: CGPoint(x: 36, y: 136), control1: CGPoint(x: 32, y: 78), control2: CGPoint(x: 26, y: 112))
        })

    static let g502X = MouseArt(
        spots: [
            0: CGRect(x: 24, y: 6, width: 25, height: 52), 1: CGRect(x: 59, y: 6, width: 27, height: 52),
            9: CGRect(x: 15, y: 14, width: 7, height: 15), 10: CGRect(x: 15, y: 31, width: 7, height: 15),
            12: CGRect(x: 51, y: 9, width: 6, height: 7), 6: CGRect(x: 49.8, y: 18, width: 2.4, height: 13),
            2: CGRect(x: 52.8, y: 18, width: 2.4, height: 13), 7: CGRect(x: 55.8, y: 18, width: 2.4, height: 13),
            11: CGRect(x: 51, y: 33, width: 6, height: 7), 8: CGRect(x: 50, y: 46, width: 8, height: 11),
            4: CGRect(x: 6, y: 52, width: 7, height: 15), 5: CGRect(x: 14, y: 56, width: 7, height: 18),
            3: CGRect(x: 14, y: 77, width: 7, height: 18),
        ],
        anchors: [
            0: CGPoint(x: 31, y: 12), 1: CGPoint(x: 79, y: 13),
            6: CGPoint(x: 51, y: 20.5), 2: CGPoint(x: 54, y: 24.5), 7: CGPoint(x: 57, y: 28.5),
        ],
        leftOrder: [0, 9, 10, 4, 5, 3],
        rightOrder: [12, 1, 6, 2, 7, 11, 8],
        shell: Path { p in
            p.move(to: CGPoint(x: 30, y: 2))
            p.addLine(to: CGPoint(x: 80, y: 2))
            p.addCurve(to: CGPoint(x: 91, y: 70), control1: CGPoint(x: 92, y: 10), control2: CGPoint(x: 89, y: 45))
            p.addCurve(to: CGPoint(x: 56, y: 148), control1: CGPoint(x: 95, y: 115), control2: CGPoint(x: 85, y: 148))
            p.addCurve(to: CGPoint(x: 12, y: 106), control1: CGPoint(x: 30, y: 148), control2: CGPoint(x: 15, y: 132))
            p.addCurve(to: CGPoint(x: 12, y: 48), control1: CGPoint(x: 1, y: 88), control2: CGPoint(x: 2, y: 62))
            p.addCurve(to: CGPoint(x: 30, y: 2), control1: CGPoint(x: 13, y: 24), control2: CGPoint(x: 13, y: 8))
            p.closeSubpath()
        },
        seams: Path { p in
            // 左右键后沿和掌托边线。
            p.move(to: CGPoint(x: 23, y: 61))
            p.addQuadCurve(to: CGPoint(x: 89, y: 61), control: CGPoint(x: 55, y: 71))
            p.move(to: CGPoint(x: 23, y: 61))
            p.addCurve(to: CGPoint(x: 30, y: 134), control1: CGPoint(x: 27, y: 88), control2: CGPoint(x: 24, y: 112))
        })
}
