import AppKit
import ApplicationServices
import Foundation

/// アクセシビリティ権限の確認と、付与されるまでの監視を行う。
///
/// 権限がないと CGEventTap を張れず「起動しているのに無反応」になる。
/// silent に放置せず、状態を呼び出し側へ伝えてメニューバーに出す。
///
/// Timer の target/selector 版を使うため NSObject を継承する。
/// ブロック版 `Timer.scheduledTimer(withTimeInterval:repeats:block:)` は @Sendable
/// クロージャを要求するため、@MainActor クラスの self を捕まえると並行性チェックを通らない。
@MainActor
public final class PermissionGuard: NSObject {
    /// kAXTrustedCheckOptionPrompt はグローバル var のため Swift 6 の並行性チェックを通らない
    /// ("not concurrency-safe because it involves shared mutable state")。
    /// 値は安定しているのでドキュメント化されたリテラルを使う。
    private static let promptOptionKey = "AXTrustedCheckOptionPrompt"

    private static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    private var timer: Timer?
    private let onTrusted: () -> Void

    public init(onTrusted: @escaping () -> Void) {
        self.onTrusted = onTrusted
        super.init()
    }

    /// 権限の有無を返す。prompt: true でシステムのダイアログを出す。
    public static func isTrusted(prompt: Bool = false) -> Bool {
        AXIsProcessTrustedWithOptions([promptOptionKey: prompt] as CFDictionary)
    }

    public static func openSystemSettings() {
        NSWorkspace.shared.open(settingsURL)
    }

    /// 権限が付与されるまで 1 秒間隔で監視する。
    /// macOS は権限付与後にアプリ再起動を要求することがあるが、
    /// ポーリングして自前でタップを張り直せば再起動は不要になる。
    public func beginPolling() {
        guard timer == nil else { return }
        let timer = Timer(
            timeInterval: 1.0,
            target: self,
            selector: #selector(checkTrusted),
            userInfo: nil,
            repeats: true
        )
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func checkTrusted() {
        guard Self.isTrusted() else { return }
        stopPolling()
        onTrusted()
    }
}
