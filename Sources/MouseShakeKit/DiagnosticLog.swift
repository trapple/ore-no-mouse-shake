import Foundation

/// 診断用のファイルロガー。実機でしか再現しない問題を追うために使う。
///
/// 常駐アプリは標準出力を持たないので、ファイルに落とさないと何も観測できない。
/// `~/Library/Logs/ore-no-mouse-shake.log` に追記する。
public final class DiagnosticLog: @unchecked Sendable {
    public static let shared = DiagnosticLog()

    private let queue = DispatchQueue(label: "com.trapple.ore-no-mouse-shake.log")
    private let handle: FileHandle?
    private let url: URL

    private init() {
        let logs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        url = logs.appendingPathComponent("ore-no-mouse-shake.log")

        try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
    }

    public func log(_ message: String) {
        queue.async { [handle] in
            guard let data = (message + "\n").data(using: .utf8) else { return }
            try? handle?.write(contentsOf: data)
        }
    }
}
