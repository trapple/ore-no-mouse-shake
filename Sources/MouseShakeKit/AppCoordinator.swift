import AppKit
import ShakeDetection

/// 各部品を配線してアプリの状態遷移を持つ。
@MainActor
public final class AppCoordinator: NSObject {
    private let preferences = Preferences()
    private var detector: ShakeDetector
    private var eventTap: EventTapController?
    private var permissionGuard: PermissionGuard?
    private var menuBar: MenuBarController?

    public override init() {
        detector = ShakeDetector(sensitivity: preferences.sensitivity)
        super.init()
    }

    public func start() {
        menuBar = MenuBarController(preferences: preferences, delegate: self)
        permissionGuard = PermissionGuard { [weak self] in
            self?.applyCurrentState()
        }

        // 初回起動時はシステムのダイアログを出して権限を促す
        _ = PermissionGuard.isTrusted(prompt: true)
        applyCurrentState()

        DiagnosticLog.shared.log(
            "=== started sensitivity=\(preferences.sensitivity.rawValue)"
                + " enabled=\(preferences.isEnabled)"
                + " tapRunning=\(eventTap?.isRunning ?? false) ===")
    }

    /// 設定と権限の現状に合わせてタップの張り直しと表示更新を行う。
    private func applyCurrentState() {
        let granted = PermissionGuard.isTrusted()

        if granted, preferences.isEnabled {
            permissionGuard?.stopPolling()
            startTapIfNeeded()
        } else {
            stopTap()
            if !granted {
                // 権限が付くまで監視し、付いたら自動でタップを張る
                permissionGuard?.beginPolling()
            }
        }

        menuBar?.refresh(permissionGranted: granted)
    }

    private func startTapIfNeeded() {
        guard eventTap == nil else { return }
        detector = ShakeDetector(sensitivity: preferences.sensitivity)

        // コールバックは @MainActor なのでそのまま呼べる
        let tap = EventTapController { [weak self] move in
            self?.handle(move)
        }

        guard tap.start() else {
            // 権限があるはずなのに張れない。silent に諦めず権限なし扱いで可視化する。
            menuBar?.refresh(permissionGranted: false)
            permissionGuard?.beginPolling()
            return
        }
        eventTap = tap
    }

    private func stopTap() {
        eventTap?.stop()
        eventTap = nil
    }

    private func handle(_ move: MouseMove) {
        // 拡大表示中はカーソルに追従させる（表示していなければ何も起きない）
        CursorHighlight.shared.follow(to: move.position)

        guard detector.feed(delta: move.delta, at: move.time) else { return }

        let destination = CursorWarper.warp(to: preferences.warpTarget)
        // OS 標準のシェイク拡大はこのワープに潰されて発火しないので、自前で描く。
        CursorHighlight.shared.flash(at: destination)

        DiagnosticLog.shared.log(
            "detected -> warped to \(preferences.warpTarget.rawValue)"
                + " (\(Int(destination.x)), \(Int(destination.y)))")
    }
}

extension AppCoordinator: MenuBarControllerDelegate {
    public func menuBarDidToggleEnabled() {
        preferences.isEnabled.toggle()
        applyCurrentState()
    }

    public func menuBarDidSelectWarpTarget(_ target: WarpTarget) {
        preferences.warpTarget = target
        applyCurrentState()
    }

    public func menuBarDidSelectSensitivity(_ sensitivity: Sensitivity) {
        preferences.sensitivity = sensitivity
        detector.sensitivity = sensitivity
        applyCurrentState()
    }

    public func menuBarDidRequestPermission() {
        PermissionGuard.openSystemSettings()
        permissionGuard?.beginPolling()
    }

    public func menuBarDidRequestQuit() {
        stopTap()
        // 実カーソルを隠したまま終了しないよう必ず戻す
        CursorHighlight.shared.restore()
        NSApplication.shared.terminate(nil)
    }
}
