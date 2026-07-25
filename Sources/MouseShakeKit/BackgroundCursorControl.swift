import CoreGraphics
import Darwin
import Foundation

/// バックグラウンドのままでも `CGDisplayHideCursor` が効くようにする。
///
/// `CGDisplayHideCursor` はフォアグラウンドのアプリからしか効かない。本アプリは
/// `LSUIElement` のバックグラウンド常駐なので、そのまま呼んでも無視される。
/// アプリをアクティブ化すれば隠せるが、ユーザーが作業中のアプリからフォーカスを奪うので採らない。
///
/// そこで非公開 API `CGSSetConnectionProperty` で自プロセスに `SetsCursorInBackground`
/// フラグを立てる。Apple が文書化していないため、macOS の更新で予告なく壊れる可能性がある。
///
/// 呼び出しは dlsym による動的解決にしてある。シンボルが将来消えてもリンクエラーで
/// 起動不能にはならず、「隠せないがワープは動く」という形で劣化する。
enum BackgroundCursorControl {
    private typealias DefaultConnection = @convention(c) () -> Int32
    private typealias SetConnectionProperty = @convention(c) (
        Int32, Int32, CFString, CFTypeRef
    ) -> Int32

    /// 一度だけ試行し、結果を保持する。
    static let isEnabled: Bool = {
        let enabled = enableCursorHidingInBackground()
        DiagnosticLog.shared.log(
            enabled
                ? "SetsCursorInBackground: 有効化に成功"
                : "SetsCursorInBackground: 有効化に失敗（実カーソルは隠れない）")
        return enabled
    }()

    private static func enableCursorHidingInBackground() -> Bool {
        // 自プロセスにロード済みのシンボルを引く。CoreGraphics はリンク済み。
        guard let handle = dlopen(nil, RTLD_LAZY) else { return false }
        defer { dlclose(handle) }

        guard let connectionSymbol = dlsym(handle, "_CGSDefaultConnection"),
              let setPropertySymbol = dlsym(handle, "CGSSetConnectionProperty"),
              let trueValue = kCFBooleanTrue
        else {
            return false
        }

        let defaultConnection = unsafeBitCast(connectionSymbol, to: DefaultConnection.self)
        let setConnectionProperty = unsafeBitCast(
            setPropertySymbol, to: SetConnectionProperty.self)

        let connection = defaultConnection()
        let status = setConnectionProperty(
            connection, connection, "SetsCursorInBackground" as CFString, trueValue)

        // CGError.success は 0
        return status == 0
    }
}
