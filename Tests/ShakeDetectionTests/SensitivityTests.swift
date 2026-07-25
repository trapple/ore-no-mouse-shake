import Foundation
import Testing
@testable import ShakeDetection

@Suite("Sensitivity")
struct SensitivityTests {
    @Test("既定は medium")
    func defaultIsMedium() {
        #expect(Sensitivity.default == .medium)
    }

    @Test("プリセットは spec の表どおり")
    func presetsMatchSpec() {
        #expect(Sensitivity.low.parameters == DetectionParameters(
            requiredReversals: 5, timeWindow: 0.400, minStrokeDistance: 60,
            reversalAngleDegrees: 150, cooldown: 1.0))
        #expect(Sensitivity.medium.parameters == DetectionParameters(
            requiredReversals: 4, timeWindow: 0.450, minStrokeDistance: 40,
            reversalAngleDegrees: 135, cooldown: 1.0))
        #expect(Sensitivity.high.parameters == DetectionParameters(
            requiredReversals: 3, timeWindow: 0.500, minStrokeDistance: 25,
            reversalAngleDegrees: 120, cooldown: 1.0))
    }

    @Test("感度が上がるほど条件が緩む")
    func higherSensitivityIsEasierToTrigger() {
        let low = Sensitivity.low.parameters
        let high = Sensitivity.high.parameters
        #expect(high.requiredReversals < low.requiredReversals)
        #expect(high.timeWindow > low.timeWindow)
        #expect(high.minStrokeDistance < low.minStrokeDistance)
        // 折り返し角の下限が小さいほど、浅い折り返しでも反転とみなす
        #expect(high.reversalAngleDegrees < low.reversalAngleDegrees)
        #expect(high.reversalCosThreshold > low.reversalCosThreshold)
    }

    @Test("reversalCosThreshold は角度の cos")
    func cosThresholdMatchesAngle() {
        #expect(abs(Sensitivity.medium.parameters.reversalCosThreshold - cos(135 * .pi / 180)) < 1e-12)
    }

    @Test("rawValue で往復できる")
    func roundTripsThroughRawValue() {
        for s in Sensitivity.allCases {
            #expect(Sensitivity(rawValue: s.rawValue) == s)
        }
    }
}
