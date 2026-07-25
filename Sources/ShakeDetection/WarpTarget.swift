/// ディスプレイの矩形。左上原点の CG 座標系で扱う。
/// CoreGraphics に依存しないよう独自に持ち、アプリ側で CGRect から変換する。
public struct DisplayRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var center: Vector2 {
        Vector2(x: x + width / 2, y: y + height / 2)
    }

    /// 左上を含み右下を含まない半開区間で判定する。
    /// 隣接するディスプレイの境界上の点が両方に属さないようにするため。
    public func contains(_ point: Vector2) -> Bool {
        point.x >= x && point.x < x + width && point.y >= y && point.y < y + height
    }
}

/// カーソルのワープ先。
public enum WarpTarget: String, CaseIterable, Sendable {
    /// 常にメインディスプレイの中央へ。
    case mainDisplayCenter
    /// カーソルが今いるディスプレイの中央へ。
    case currentDisplayCenter

    public static let `default` = WarpTarget.mainDisplayCenter
}

/// ワープ先の座標を決める。
/// カレントモードでどのディスプレイにも属さない場合はメインへフォールバックする
/// （ディスプレイ構成の変更中などに起こりうる）。
public func resolveWarpPoint(
    target: WarpTarget,
    cursor: Vector2,
    mainDisplay: DisplayRect,
    displays: [DisplayRect]
) -> Vector2 {
    switch target {
    case .mainDisplayCenter:
        mainDisplay.center
    case .currentDisplayCenter:
        displays.first { $0.contains(cursor) }?.center ?? mainDisplay.center
    }
}
