import CoreGraphics
import Foundation
import ShakeDetection

/// マウス移動イベント 1 件。
public struct MouseMove: Sendable {
    public let delta: Vector2
    /// カーソルの絶対位置（CG 座標系）。
    public let position: Vector2
    public let time: TimeInterval
}

/// CGEventTap を張ってマウス移動を購読する。
///
/// タップは listenOnly で張る。イベントを改変しないので、
/// 万一この処理が詰まってもユーザーのマウス操作自体は壊れない。
public final class EventTapController {
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let clock = MonotonicClock()
    /// 通知は必ずメインアクタ上で行う。ランループソースをメインランループに載せているため。
    private let onMouseMove: @MainActor (MouseMove) -> Void

    public private(set) var isRunning = false

    public init(onMouseMove: @escaping @MainActor (MouseMove) -> Void) {
        self.onMouseMove = onMouseMove
    }

    deinit { stop() }

    /// タップを張る。権限がない等で失敗したら false。
    @discardableResult
    public func start() -> Bool {
        guard !isRunning else { return true }

        let mask = (1 << CGEventType.mouseMoved.rawValue)
            | (1 << CGEventType.leftMouseDragged.rawValue)
            | (1 << CGEventType.rightMouseDragged.rawValue)
            | (1 << CGEventType.otherMouseDragged.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<EventTapController>.fromOpaque(userInfo)
                .takeUnretainedValue()
            controller.handle(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(mask),
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.tap = tap
        self.runLoopSource = source
        isRunning = true
        return true
    }

    /// タップを破棄する。Enabled をオフにしたときは張ったままにせず必ずここを通す。
    public func stop() {
        guard let tap else {
            isRunning = false
            return
        }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CFMachPortInvalidate(tap)
        self.tap = nil
        self.runLoopSource = nil
        isRunning = false
    }

    private func handle(type: CGEventType, event: CGEvent) {
        // 処理が重いと macOS がタップを切り離す。放置すると二度と反応しなくなるので張り直す。
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }

        let delta = Vector2(
            x: Double(event.getIntegerValueField(.mouseEventDeltaX)),
            y: Double(event.getIntegerValueField(.mouseEventDeltaY))
        )

        // 時刻はイベントのタイムスタンプではなく受信時刻を使う。
        // CGEvent.timestamp の単位は mach tick とナノ秒のどちらとも解釈でき、
        // Apple Silicon では両者が 41.7 倍ずれる。取り違えると時間窓の判定が壊れ、
        // 「まったく発火しない」あるいは「常時発火する」という形で現れる。
        // イベントはメインランループに同期配送されるので、450ms の窓に対して
        // 受信時刻との差は無視できる。単位の曖昧さを持ち込まないこちらを採る。
        let location = event.location
        let move = MouseMove(
            delta: delta,
            position: Vector2(x: Double(location.x), y: Double(location.y)),
            time: clock.now())

        // ランループソースはメインランループに載せているので、ここは必ずメインスレッド。
        // ただし `MainActor.assumeIsolated { onMouseMove(move) }` と書くと self ごと
        // クロージャに渡ることになり "sending 'self' risks causing data races" で
        // コンパイルが通らない。ハンドラだけをローカルに取り出してから渡す。
        let handler = onMouseMove
        MainActor.assumeIsolated { handler(move) }
    }
}
