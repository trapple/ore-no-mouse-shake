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

        move(to: CGPoint(x: point.x, y: point.y))

        return point
    }

    /// カーソルを指定位置へ移動させる。
    ///
    /// `CGWarpMouseCursorPosition` は使わない。移動イベントを生成せず、直後に
    /// ローカルイベントの抑制期間が入るため、カーソルが一瞬固まる。
    /// `CGAssociateMouseAndMouseCursorPosition(1)` を添える定番の緩和策でも
    /// 解消しなかった（実機で確認）。
    ///
    /// 代わりに `mouseMoved` イベントを HID レベルに送り込む。通常のマウス移動と
    /// 同じ経路を通るので抑制期間が発生せず、直後からマウス操作がそのまま効く。
    private static func move(to point: CGPoint) {
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else { return }

        event.post(tap: .cghidEventTap)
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
