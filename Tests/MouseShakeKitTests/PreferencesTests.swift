import Foundation
import ShakeDetection
import Testing
@testable import MouseShakeKit

@Suite("Preferences")
struct PreferencesTests {
    /// テストごとに独立した suite を使い、実ユーザーの設定を汚さない。
    private func makeDefaults(_ name: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: "test.ore-no-mouse-shake.\(name)")!
        defaults.removePersistentDomain(forName: "test.ore-no-mouse-shake.\(name)")
        return defaults
    }

    @Test("既定値は有効・メイン中央・medium")
    func defaultsMatchSpec() {
        let preferences = Preferences(defaults: makeDefaults(#function))
        #expect(preferences.isEnabled)
        #expect(preferences.warpTarget == .mainDisplayCenter)
        #expect(preferences.sensitivity == .medium)
    }

    @Test("書き込んだ値が読み戻せる")
    func persistsWrittenValues() {
        let defaults = makeDefaults(#function)
        // setter が nonmutating なので let で書き換えられる
        let preferences = Preferences(defaults: defaults)
        preferences.isEnabled = false
        preferences.warpTarget = .currentDisplayCenter
        preferences.sensitivity = .high

        // 同じ UserDefaults から作り直しても保持されている
        let reloaded = Preferences(defaults: defaults)
        #expect(reloaded.isEnabled == false)
        #expect(reloaded.warpTarget == .currentDisplayCenter)
        #expect(reloaded.sensitivity == .high)
    }

    @Test("未知の文字列が入っていたら既定値へフォールバックする")
    func fallsBackOnUnknownRawValue() {
        let defaults = makeDefaults(#function)
        defaults.set("nonsense", forKey: "warpTarget")
        defaults.set("ludicrous", forKey: "sensitivity")

        let preferences = Preferences(defaults: defaults)
        #expect(preferences.warpTarget == .mainDisplayCenter)
        #expect(preferences.sensitivity == .medium)
    }
}
