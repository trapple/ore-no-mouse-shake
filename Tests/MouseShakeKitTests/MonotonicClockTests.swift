import Darwin
import Foundation
import Testing
@testable import MouseShakeKit

@Suite("MonotonicClock")
struct MonotonicClockTests {
    @Test("mach 絶対時間を systemUptime と一致する秒に変換する")
    func matchesSystemUptime() {
        let clock = MonotonicClock()
        let machTime = mach_absolute_time()
        let uptime = ProcessInfo.processInfo.systemUptime

        // どちらも起動からの経過秒数。取得タイミングの差だけずれる。
        #expect(abs(clock.seconds(fromMachTime: machTime) - uptime) < 0.1)
    }

    @Test("now は単調増加する")
    func nowIsMonotonic() {
        let clock = MonotonicClock()
        let first = clock.now()
        var spin = 0
        while clock.now() == first && spin < 1_000_000 { spin += 1 }
        #expect(clock.now() >= first)
    }

    @Test("経過時間の差が正しくスケールされる")
    func elapsedIntervalIsAccurate() {
        let clock = MonotonicClock()
        let start = clock.now()
        Thread.sleep(forTimeInterval: 0.05)
        let elapsed = clock.now() - start

        // 50ms 寝たので、スケールが正しければ 0.04〜0.20 秒に収まる。
        // 41.7 倍ずれていれば 0.0012 秒程度になり、この範囲を外れる。
        #expect(elapsed > 0.04)
        #expect(elapsed < 0.20)
    }
}
