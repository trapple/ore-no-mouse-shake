import Darwin
import Foundation

/// mach 絶対時間を秒に変換する。
///
/// mach_absolute_time() の単位はナノ秒ではなく、機種依存の tick である。
/// Apple Silicon の検証機では timebase が numer=125 / denom=3 であり、
/// 生の値を 1e9 で割ると約 41.7 倍ずれる。この誤りは
/// 「時間窓が極端に短くなって検出が一切成立しない」という形で現れるため、
/// 変換は必ずこの型を通す。
///
/// 単調増加であり NTP 補正の影響を受けないので、時間窓の判定に使える。
public struct MonotonicClock: Sendable {
    /// mach tick を秒に変換する係数。
    private let secondsPerTick: Double

    public init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        secondsPerTick = Double(info.numer) / Double(info.denom) / 1_000_000_000
    }

    public func seconds(fromMachTime machTime: UInt64) -> TimeInterval {
        Double(machTime) * secondsPerTick
    }

    public func now() -> TimeInterval {
        seconds(fromMachTime: mach_absolute_time())
    }
}
