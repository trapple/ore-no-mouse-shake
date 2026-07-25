/// 2 次元ベクトル。CoreGraphics に依存しないよう独自に持つ。
public struct Vector2: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vector2(x: 0, y: 0)

    public var length: Double { (x * x + y * y).squareRoot() }

    /// 浮動小数の誤差を考慮した零判定。
    public var isEffectivelyZero: Bool { length < 1e-9 }

    /// 単位ベクトル。零ベクトルには方向がないので nil を返す。
    public func normalized() -> Vector2? {
        let len = length
        guard len >= 1e-9 else { return nil }
        return Vector2(x: x / len, y: y / len)
    }

    public func dot(_ other: Vector2) -> Double { x * other.x + y * other.y }

    public static func + (lhs: Vector2, rhs: Vector2) -> Vector2 {
        Vector2(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    /// 2 ベクトルのなす角の cos。どちらかが零ベクトルなら nil。
    /// 誤差で ±1 をわずかに超えることがあるのでクランプする。
    public func cosAngle(to other: Vector2) -> Double? {
        guard let a = normalized(), let b = other.normalized() else { return nil }
        return min(1, max(-1, a.dot(b)))
    }
}
