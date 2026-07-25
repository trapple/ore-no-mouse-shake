import Foundation
import ShakeDetection

/// 指定方向への往復シェイクを合成する。
///
/// - Parameters:
///   - angleDegrees: 振る方向。0=水平、90=垂直、45=斜め。
///   - strokes: 片道ストローク数。反転回数は strokes - 1 になる。
///   - strokeLength: 1 ストロークの移動距離（px）。
///   - samplesPerStroke: 1 ストロークを何イベントに分割するか。
///   - interval: イベント間隔（秒）。
///   - perpendicularNoise: 進行方向と直交する向きに乗せる決定論的なノイズ振幅（px）。
///     完全な直線往復だと折り返し角が常に 180 度になり、角度閾値のテストが素通りするため。
func shakeEvents(
    angleDegrees: Double,
    strokes: Int,
    strokeLength: Double,
    samplesPerStroke: Int = 4,
    interval: TimeInterval = 0.03,
    start: TimeInterval = 0,
    perpendicularNoise: Double = 0
) -> [(delta: Vector2, time: TimeInterval)] {
    let radians = angleDegrees * .pi / 180
    let direction = Vector2(x: cos(radians), y: sin(radians))
    let perpendicular = Vector2(x: -direction.y, y: direction.x)
    let step = strokeLength / Double(samplesPerStroke)

    var events: [(delta: Vector2, time: TimeInterval)] = []
    var time = start
    var index = 0

    for stroke in 0..<strokes {
        let sign: Double = stroke.isMultiple(of: 2) ? 1 : -1
        for _ in 0..<samplesPerStroke {
            // 乱数を使わず決定論的に揺らす（テストの再現性のため）
            let noise = perpendicularNoise * sin(Double(index) * 1.7)
            let delta = Vector2(
                x: direction.x * step * sign + perpendicular.x * noise,
                y: direction.y * step * sign + perpendicular.y * noise
            )
            events.append((delta, time))
            time += interval
            index += 1
        }
    }
    return events
}

/// 円軌道の移動イベントを合成する。誤爆しないことの確認に使う。
func circleEvents(
    radius: Double,
    turns: Double,
    samples: Int,
    interval: TimeInterval,
    start: TimeInterval = 0
) -> [(delta: Vector2, time: TimeInterval)] {
    func position(_ i: Int) -> Vector2 {
        let theta = 2 * .pi * turns * Double(i) / Double(samples)
        return Vector2(x: radius * cos(theta), y: radius * sin(theta))
    }

    var events: [(delta: Vector2, time: TimeInterval)] = []
    for i in 1...samples {
        let previous = position(i - 1)
        let current = position(i)
        let delta = Vector2(x: current.x - previous.x, y: current.y - previous.y)
        events.append((delta, start + Double(i) * interval))
    }
    return events
}

/// イベント列を流して、最初に検出が成立したインデックスを返す。成立しなければ nil。
func firstDetectionIndex(
    _ events: [(delta: Vector2, time: TimeInterval)],
    sensitivity: Sensitivity = .default
) -> Int? {
    var detector = ShakeDetector(sensitivity: sensitivity)
    for (index, event) in events.enumerated() {
        if detector.feed(delta: event.delta, at: event.time) {
            return index
        }
    }
    return nil
}
