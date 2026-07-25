import Foundation

/// 検出パラメータ一式。感度プリセットから導出される。
public struct DetectionParameters: Equatable, Sendable {
    /// 時間窓内に必要な反転回数。
    public var requiredReversals: Int
    /// 反転を数える時間窓（秒）。
    public var timeWindow: TimeInterval
    /// 反転として認めるストロークの最小累積距離（px）。手ブレ棄却に使う。
    public var minStrokeDistance: Double
    /// 「折り返した」とみなす方向転換角の下限（度）。円運動の棄却に使う。
    public var reversalAngleDegrees: Double
    /// 検出後、次の判定を止める時間（秒）。
    public var cooldown: TimeInterval

    public init(
        requiredReversals: Int,
        timeWindow: TimeInterval,
        minStrokeDistance: Double,
        reversalAngleDegrees: Double,
        cooldown: TimeInterval
    ) {
        self.requiredReversals = requiredReversals
        self.timeWindow = timeWindow
        self.minStrokeDistance = minStrokeDistance
        self.reversalAngleDegrees = reversalAngleDegrees
        self.cooldown = cooldown
    }

    /// 折り返し判定に使う cos 閾値。ストローク方向との cos がこれを下回ったら折り返し。
    public var reversalCosThreshold: Double {
        cos(reversalAngleDegrees * .pi / 180)
    }
}

/// 感度プリセット。メニューから 3 段階で選ぶ。
public enum Sensitivity: String, CaseIterable, Sendable {
    case low
    case medium
    case high

    public static let `default` = Sensitivity.medium

    public var parameters: DetectionParameters {
        switch self {
        case .low:
            DetectionParameters(
                requiredReversals: 5, timeWindow: 0.400, minStrokeDistance: 60,
                reversalAngleDegrees: 150, cooldown: 1.0)
        case .medium:
            DetectionParameters(
                requiredReversals: 4, timeWindow: 0.450, minStrokeDistance: 40,
                reversalAngleDegrees: 135, cooldown: 1.0)
        case .high:
            DetectionParameters(
                requiredReversals: 3, timeWindow: 0.500, minStrokeDistance: 25,
                reversalAngleDegrees: 120, cooldown: 1.0)
        }
    }
}
