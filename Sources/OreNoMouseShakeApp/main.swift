import AppKit
import MouseShakeKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let coordinator = AppCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        coordinator.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // どの経路で終了しても実カーソルを戻す
        CursorHighlight.shared.restore()
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
// Dock にもメニューバー（アプリメニュー）にも出さない常駐アプリにする
application.setActivationPolicy(.accessory)
application.run()
