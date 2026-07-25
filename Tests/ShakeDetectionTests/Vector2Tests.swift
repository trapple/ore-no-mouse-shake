import Testing
@testable import ShakeDetection

@Suite("Vector2")
struct Vector2Tests {
    @Test("length はユークリッド距離")
    func lengthIsEuclidean() {
        #expect(Vector2(x: 3, y: 4).length == 5)
    }

    @Test("零ベクトルは正規化できない")
    func zeroVectorHasNoDirection() {
        #expect(Vector2.zero.normalized() == nil)
        #expect(Vector2.zero.isEffectivelyZero)
    }

    @Test("同方向の cos は 1、逆方向は -1、直交は 0")
    func cosAngleCoversBasicDirections() {
        let right = Vector2(x: 10, y: 0)
        #expect(abs(right.cosAngle(to: Vector2(x: 5, y: 0))! - 1) < 1e-9)
        #expect(abs(right.cosAngle(to: Vector2(x: -5, y: 0))! + 1) < 1e-9)
        #expect(abs(right.cosAngle(to: Vector2(x: 0, y: 7))!) < 1e-9)
    }

    @Test("零ベクトルとの cos は nil")
    func cosAngleWithZeroIsNil() {
        #expect(Vector2(x: 1, y: 1).cosAngle(to: .zero) == nil)
    }

    @Test("加算は成分ごと")
    func additionIsComponentwise() {
        #expect(Vector2(x: 1, y: 2) + Vector2(x: 3, y: 4) == Vector2(x: 4, y: 6))
    }
}
