import Foundation
import Testing
@testable import ShakeDetection

@Suite("方向不変性と棄却条件")
struct ShakeRejectionTests {
    @Test("水平・斜め・垂直で同じ振りが同じタイミングで成立する", arguments: [0.0, 45.0, 90.0, 135.0, 180.0, 270.0])
    func detectionIsDirectionInvariant(angle: Double) {
        let baseline = firstDetectionIndex(
            shakeEvents(angleDegrees: 0, strokes: 6, strokeLength: 60, perpendicularNoise: 3))
        let rotated = firstDetectionIndex(
            shakeEvents(angleDegrees: angle, strokes: 6, strokeLength: 60, perpendicularNoise: 3))

        #expect(baseline != nil)
        #expect(rotated == baseline)
    }

    @Test("最小ストローク未満の手ブレは何回続いても成立しない", arguments: [0.0, 45.0, 90.0])
    func rejectsJitter(angle: Double) {
        // medium の minStrokeDistance は 40px。20px の往復を 40 ストローク流す。
        let events = shakeEvents(
            angleDegrees: angle, strokes: 40, strokeLength: 20, samplesPerStroke: 2, interval: 0.008)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("円を描く動きでは成立しない")
    func rejectsCircularMotion() {
        // 折り返し角 135 度は円弧 270 度ごとに 1 反転しか生まない。
        // 2 周 = 720 度 なので反転は 2 回どまりで、必要な 4 回に届かない。
        let events = circleEvents(radius: 100, turns: 2, samples: 200, interval: 0.003)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("十分大きい円でも周回数が足りなければ成立しない")
    func rejectsLargeCircle() {
        let events = circleEvents(radius: 300, turns: 1.5, samples: 150, interval: 0.004)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("感度 high は low より少ない往復で成立する")
    func highSensitivityTriggersEarlier() {
        // low は 400ms の窓に 5 反転を要求する。1 ストローク 0.12 秒（interval 0.03）だと
        // 窓に最大 4 反転しか入らず low が永久に成立しないため、
        // 意図的に速い振り（interval 0.015 = 1 ストローク 0.06 秒）を与える。
        // ストローク長も low の最小 60px を満たす 70px にする。
        let events = shakeEvents(angleDegrees: 0, strokes: 8, strokeLength: 70, interval: 0.015)
        let high = firstDetectionIndex(events, sensitivity: .high)
        let low = firstDetectionIndex(events, sensitivity: .low)
        #expect(high != nil)
        #expect(low != nil)
        #expect(high! < low!)
    }

    @Test("感度 low は最小ストローク 60px 未満の振りを弾く")
    func lowSensitivityRejectsShortStrokes() {
        let events = shakeEvents(angleDegrees: 30, strokes: 12, strokeLength: 45)
        #expect(firstDetectionIndex(events, sensitivity: .low) == nil)
        // 同じ振りでも high（最小 25px）なら成立する
        #expect(firstDetectionIndex(events, sensitivity: .high) != nil)
    }
}
