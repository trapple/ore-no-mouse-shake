import Foundation
import Testing
@testable import ShakeDetection

@Suite("ShakeDetector の骨格")
struct ShakeDetectorSkeletonTests {
    @Test("十分な往復で成立する")
    func detectsSufficientShake() {
        let events = shakeEvents(angleDegrees: 0, strokes: 6, strokeLength: 60)
        #expect(firstDetectionIndex(events) != nil)
    }

    @Test("反転が足りなければ成立しない")
    func rejectsTooFewReversals() {
        // medium は 4 反転必要。3 ストローク = 2 反転。
        let events = shakeEvents(angleDegrees: 0, strokes: 3, strokeLength: 60)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("反転が時間窓の外に散っていれば成立しない")
    func rejectsSlowShake() {
        // interval を大きくして 1 ストローク 0.8 秒にする。窓は 450ms。
        let events = shakeEvents(angleDegrees: 0, strokes: 8, strokeLength: 60, interval: 0.2)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("一直線の移動では成立しない")
    func rejectsStraightMove() {
        let events = shakeEvents(angleDegrees: 0, strokes: 1, strokeLength: 600, samplesPerStroke: 40)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("成立直後はクールダウンで再発火しない")
    func doesNotRefireDuringCooldown() {
        var detector = ShakeDetector(sensitivity: .medium)
        let first = shakeEvents(angleDegrees: 0, strokes: 6, strokeLength: 60)
        var detections = 0
        for event in first where detector.feed(delta: event.delta, at: event.time) {
            detections += 1
        }
        #expect(detections == 1)

        // 直後（クールダウン 1.0 秒の内側）に同じ振りを流しても発火しない
        let duringCooldown = shakeEvents(
            angleDegrees: 0, strokes: 6, strokeLength: 60, start: first.last!.time + 0.05)
        for event in duringCooldown {
            #expect(detector.feed(delta: event.delta, at: event.time) == false)
        }
    }

    @Test("クールダウン明けは再び成立する")
    func refiresAfterCooldown() {
        var detector = ShakeDetector(sensitivity: .medium)
        let first = shakeEvents(angleDegrees: 0, strokes: 6, strokeLength: 60)
        for event in first { _ = detector.feed(delta: event.delta, at: event.time) }

        let afterCooldown = shakeEvents(
            angleDegrees: 0, strokes: 6, strokeLength: 60, start: first.last!.time + 1.5)
        var detected = false
        for event in afterCooldown where detector.feed(delta: event.delta, at: event.time) {
            detected = true
        }
        #expect(detected)
    }

    @Test("零ベクトルは無視される")
    func ignoresZeroDelta() {
        var detector = ShakeDetector(sensitivity: .medium)
        #expect(detector.feed(delta: .zero, at: 0) == false)
        #expect(detector.feed(delta: .zero, at: 1) == false)
    }

    @Test("感度を変えると状態がリセットされる")
    func changingSensitivityResetsState() {
        var detector = ShakeDetector(sensitivity: .medium)
        let events = shakeEvents(angleDegrees: 0, strokes: 4, strokeLength: 60)
        for event in events { _ = detector.feed(delta: event.delta, at: event.time) }

        detector.sensitivity = .high
        // リセット済みなので、残り 2 ストローク（1 反転）では成立しない
        let tail = shakeEvents(
            angleDegrees: 0, strokes: 2, strokeLength: 60, start: events.last!.time + 0.03)
        for event in tail {
            #expect(detector.feed(delta: event.delta, at: event.time) == false)
        }
    }
}
