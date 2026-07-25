import Foundation

/// マウスの移動ベクトル列からシェイク動作を検出する状態機械。
///
/// 時計を持たず、時刻は呼び出し側が単調増加の経過秒数として渡す。
/// これによりテストで任意の時系列を即座に合成できる。
public struct ShakeDetector: Sendable {
    /// 感度。変更すると検出途中の状態はリセットされる。
    public var sensitivity: Sensitivity {
        didSet { reset() }
    }

    /// 現在のストロークの累積移動ベクトル。
    private var strokeVector: Vector2 = .zero
    /// 時間窓内に観測した反転の時刻。
    private var reversalTimestamps: [TimeInterval] = []
    /// この時刻までは判定を止める。
    private var cooldownUntil: TimeInterval = -.infinity

    public init(sensitivity: Sensitivity = .default) {
        self.sensitivity = sensitivity
    }

    /// 時間窓に残っている反転の数。診断用。
    public var pendingReversalCount: Int { reversalTimestamps.count }

    /// 現在のストロークの累積距離。診断用。
    public var currentStrokeLength: Double { strokeVector.length }

    /// ストロークと反転履歴を捨てる。クールダウンは保持する。
    public mutating func reset() {
        strokeVector = .zero
        reversalTimestamps.removeAll(keepingCapacity: true)
    }

    /// マウス移動を 1 件与える。シェイクが成立したら true。
    public mutating func feed(delta: Vector2, at time: TimeInterval) -> Bool {
        let parameters = sensitivity.parameters

        guard time >= cooldownUntil else { return false }
        guard !delta.isEffectivelyZero else { return false }

        if strokeVector.isEffectivelyZero {
            strokeVector = delta
            return false
        }

        if let cosine = strokeVector.cosAngle(to: delta), cosine < parameters.reversalCosThreshold {
            // 進行方向が閾値を超えて折り返した。
            // 直前ストロークが十分な長さを持つときだけ反転として数える。
            // これがないと、ゆっくりした通常操作の微細な揺れで反転が積み上がって暴発する。
            if strokeVector.length >= parameters.minStrokeDistance {
                reversalTimestamps.append(time)
            }
            strokeVector = delta
        } else {
            strokeVector = strokeVector + delta
        }

        reversalTimestamps.removeAll { time - $0 > parameters.timeWindow }

        if reversalTimestamps.count >= parameters.requiredReversals {
            cooldownUntil = time + parameters.cooldown
            reset()
            return true
        }
        return false
    }
}
