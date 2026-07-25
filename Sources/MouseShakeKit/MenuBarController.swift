import AppKit
import ShakeDetection

@MainActor
public protocol MenuBarControllerDelegate: AnyObject {
    func menuBarDidToggleEnabled()
    func menuBarDidSelectWarpTarget(_ target: WarpTarget)
    func menuBarDidSelectSensitivity(_ sensitivity: Sensitivity)
    func menuBarDidRequestPermission()
    func menuBarDidRequestQuit()
}

/// メニューバーの常駐アイコンとメニュー。状態はここに集約して可視化する。
@MainActor
public final class MenuBarController {
    private let statusItem: NSStatusItem
    private let preferences: Preferences
    private weak var delegate: MenuBarControllerDelegate?

    private let permissionItem = NSMenuItem(
        title: "アクセシビリティ権限を許可…", action: nil, keyEquivalent: "")
    private let enabledItem = NSMenuItem(title: "Enabled", action: nil, keyEquivalent: "")
    private var warpTargetItems: [WarpTarget: NSMenuItem] = [:]
    private var sensitivityItems: [Sensitivity: NSMenuItem] = [:]

    public init(preferences: Preferences, delegate: MenuBarControllerDelegate) {
        self.preferences = preferences
        self.delegate = delegate
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        buildMenu()
    }

    private func buildMenu() {
        let menu = NSMenu()

        permissionItem.target = self
        permissionItem.action = #selector(handlePermission)
        menu.addItem(permissionItem)
        menu.addItem(.separator())

        enabledItem.target = self
        enabledItem.action = #selector(handleToggleEnabled)
        menu.addItem(enabledItem)
        menu.addItem(.separator())

        menu.addItem(sectionHeader("Warp to"))
        for target in WarpTarget.allCases {
            let item = NSMenuItem(
                title: title(for: target), action: #selector(handleWarpTarget(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = target.rawValue
            item.indentationLevel = 1
            menu.addItem(item)
            warpTargetItems[target] = item
        }
        menu.addItem(.separator())

        menu.addItem(sectionHeader("Sensitivity"))
        for sensitivity in Sensitivity.allCases {
            let item = NSMenuItem(
                title: title(for: sensitivity), action: #selector(handleSensitivity(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = sensitivity.rawValue
            item.indentationLevel = 1
            menu.addItem(item)
            sensitivityItems[sensitivity] = item
        }
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit", action: #selector(handleQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func sectionHeader(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func title(for target: WarpTarget) -> String {
        switch target {
        case .mainDisplayCenter: "Main display center"
        case .currentDisplayCenter: "Current display center"
        }
    }

    private func title(for sensitivity: Sensitivity) -> String {
        switch sensitivity {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    /// 設定と権限状態をメニュー・アイコンに反映する。
    public func refresh(permissionGranted: Bool) {
        permissionItem.isHidden = permissionGranted

        enabledItem.state = preferences.isEnabled ? .on : .off
        for (target, item) in warpTargetItems {
            item.state = (target == preferences.warpTarget) ? .on : .off
        }
        for (sensitivity, item) in sensitivityItems {
            item.state = (sensitivity == preferences.sensitivity) ? .on : .off
        }

        let symbolName: String
        let description: String
        if !permissionGranted {
            symbolName = "exclamationmark.triangle"
            description = "アクセシビリティ権限がありません"
        } else if preferences.isEnabled {
            symbolName = "cursorarrow.motionlines"
            description = "有効"
        } else {
            symbolName = "cursorarrow"
            description = "無効"
        }

        statusItem.button?.image = NSImage(
            systemSymbolName: symbolName, accessibilityDescription: description)
        statusItem.button?.appearsDisabled = permissionGranted && !preferences.isEnabled
    }

    @objc private func handleToggleEnabled() { delegate?.menuBarDidToggleEnabled() }
    @objc private func handlePermission() { delegate?.menuBarDidRequestPermission() }
    @objc private func handleQuit() { delegate?.menuBarDidRequestQuit() }

    @objc private func handleWarpTarget(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let target = WarpTarget(rawValue: raw) else { return }
        delegate?.menuBarDidSelectWarpTarget(target)
    }

    @objc private func handleSensitivity(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let sensitivity = Sensitivity(rawValue: raw) else { return }
        delegate?.menuBarDidSelectSensitivity(sensitivity)
    }
}
