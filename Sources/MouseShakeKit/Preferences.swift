import Foundation
import ShakeDetection

/// UserDefaults に載せる設定。メニューからの操作をそのまま永続化する。
///
/// setter を nonmutating にしてあるので、保持側は `let` で持てる。
/// Sendable には適合させない（UserDefaults の適合状況が SDK 依存のため）。
/// 本アプリではメインアクタからのみ触る。
public struct Preferences {
    private enum Key {
        static let enabled = "enabled"
        static let warpTarget = "warpTarget"
        static let sensitivity = "sensitivity"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.enabled: true,
            Key.warpTarget: WarpTarget.default.rawValue,
            Key.sensitivity: Sensitivity.default.rawValue,
        ])
    }

    public var isEnabled: Bool {
        get { defaults.bool(forKey: Key.enabled) }
        nonmutating set { defaults.set(newValue, forKey: Key.enabled) }
    }

    /// 未知の文字列が保存されていたら既定値に倒す。
    /// 設定ファイルを手で壊されても起動不能にしないため。
    public var warpTarget: WarpTarget {
        get {
            guard let raw = defaults.string(forKey: Key.warpTarget) else { return .default }
            return WarpTarget(rawValue: raw) ?? .default
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Key.warpTarget) }
    }

    public var sensitivity: Sensitivity {
        get {
            guard let raw = defaults.string(forKey: Key.sensitivity) else { return .default }
            return Sensitivity(rawValue: raw) ?? .default
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Key.sensitivity) }
    }
}
