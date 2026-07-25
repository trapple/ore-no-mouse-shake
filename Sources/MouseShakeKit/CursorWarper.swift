import CoreGraphics
import ShakeDetection

/// カーソルを指定のワープ先へ移動させる。
///
/// 座標はすべて左上原点の CG 座標系で扱う。NSScreen（左下原点）は使わない。
public enum CursorWarper {
    /// カーソルを移動させ、移動先の座標を返す。
    @discardableResult
    public static func warp(to target: WarpTarget) -> Vector2 {
        let point = resolveWarpPoint(
            target: target,
            cursor: currentCursorPosition(),
            mainDisplay: mainDisplayRect(),
            displays: activeDisplayRects()
        )

        CGWarpMouseCursorPosition(CGPoint(x: point.x, y: point.y))
        // ワープ直後にマウス入力が一瞬吸われるのを防ぐ。
        CGAssociateMouseAndMouseCursorPosition(1)

        return point
    }

    /// 現在のカーソル位置。CGEvent 由来なので CG 座標系で返る。
    public static func currentCursorPosition() -> Vector2 {
        let location = CGEvent(source: nil)?.location ?? .zero
        return Vector2(x: Double(location.x), y: Double(location.y))
    }

    public static func mainDisplayRect() -> DisplayRect {
        DisplayRect(CGDisplayBounds(CGMainDisplayID()))
    }

    public static func activeDisplayRects() -> [DisplayRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }

        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }

        return ids.prefix(Int(count)).map { DisplayRect(CGDisplayBounds($0)) }
    }
}

extension DisplayRect {
    /// CGRect から変換する。ShakeDetection は CoreGraphics に依存しないので、
    /// 変換はアプリ側のこのアダプタが担う。
    init(_ rect: CGRect) {
        self.init(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.size.width),
            height: Double(rect.size.height)
        )
    }
}
