import AppKit
import CoreGraphics
import ShakeDetection

/// ワープ先で拡大カーソルを一定時間描くオーバーレイ。
///
/// OS 標準のシェイク拡大は、こちらのワープが移動履歴をリセットしてしまうため併存しない
/// （実機で確認済み）。そこで拡大表示は自前で描く。
///
/// 表示中は実カーソルを隠し、画面に出るポインタを拡大像ひとつだけにする。
/// 拡大像を重ねる方式（そのまま拡大 / 半透明シルエット）も試したが、実カーソルが必ず
/// 一緒に見えるという構造的な問題があり、装飾を変えても解消しなかった。
///
/// 引き換えに、拡大像の移動は CGEventTap 経由なので WindowServer が直接描く実カーソルより
/// 20〜40ms 遅れる。実カーソルを隠している間はその遅れが直接見える。
@MainActor
public final class CursorHighlight: NSObject {
    public static let shared = CursorHighlight()

    /// カーソル画像の拡大倍率。
    private let scale: CGFloat = 3.5
    /// 拡大像をそのまま見せる時間。
    private let holdDuration: TimeInterval = 0.8
    /// フェードアウトにかける時間。
    /// hold + fade が検出のクールダウン（1.0 秒）と一致するので、
    /// 表示が消えるのと次に振れるようになるタイミングが揃う。
    private let fadeDuration: TimeInterval = 0.2

    private var window: NSWindow?
    private var dismissTimer: Timer?
    /// 追従時に原点を再計算するために、表示中の画像の寸法を保持する。
    private var hotSpot: NSPoint = .zero
    private var scaledSize: NSSize = .zero
    /// 実カーソルを隠しているか。隠す／戻すの呼び出しはこれでバランスを取る。
    private var didHideSystemCursor = false

    private override init() { super.init() }

    /// 指定位置（CG 座標系）に拡大カーソルを出す。
    public func flash(at point: Vector2) {
        // 連続でワープしたときは前回のオーバーレイを畳んで出し直す
        dismissTimer?.invalidate()
        dismissTimer = nil
        window?.orderOut(nil)
        window = nil

        let cursor = NSCursor.currentSystem ?? NSCursor.arrow
        let image = cursor.image
        guard image.size.width > 0, image.size.height > 0 else { return }

        hotSpot = cursor.hotSpot
        scaledSize = NSSize(
            width: image.size.width * scale,
            height: image.size.height * scale)
        let origin = windowOrigin(
            forCursorAt: point, hotSpot: hotSpot, scaledSize: scaledSize)

        let window = NSWindow(
            contentRect: NSRect(origin: origin, size: scaledSize),
            styleMask: .borderless,
            backing: .buffered,
            defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.collectionBehavior = [
            .canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle,
        ]
        window.animationBehavior = .none

        let imageView = NSImageView(frame: NSRect(origin: .zero, size: scaledSize))
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        window.contentView = imageView

        window.alphaValue = 1
        window.orderFrontRegardless()
        self.window = window

        hideSystemCursor()

        let timer = Timer(
            timeInterval: holdDuration,
            target: self,
            selector: #selector(beginFadeOut),
            userInfo: nil,
            repeats: false)
        RunLoop.main.add(timer, forMode: .common)
        dismissTimer = timer
    }

    /// 表示中なら拡大像をカーソルに追従させる。表示していなければ何もしない。
    ///
    /// 据え置きにすると、表示時間の間にユーザーがマウスを動かしたとき拡大像だけが
    /// ワープ先に取り残されて「幽霊カーソル」に見える。
    public func follow(to point: Vector2) {
        guard let window else { return }
        window.setFrameOrigin(
            windowOrigin(forCursorAt: point, hotSpot: hotSpot, scaledSize: scaledSize))
    }

    /// 表示を畳んで実カーソルを戻す。アプリ終了前に必ず呼ぶ。
    public func restore() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        window?.orderOut(nil)
        window = nil
        showSystemCursor()
    }

    /// 拡大像のホットスポットが `point` に重なるようウィンドウ原点を求める。
    ///
    /// ここだけは NSScreen を使う。NSWindow の座標が左下原点の Cocoa 座標系で
    /// 定義されている以上、CG 座標系（左上原点）からの変換は避けられない。
    /// 変換をこの 1 箇所に閉じ込め、それ以外では CG 座標系のまま扱う。
    private func windowOrigin(
        forCursorAt point: Vector2, hotSpot: NSPoint, scaledSize: NSSize
    ) -> NSPoint {
        // メニューバーのあるディスプレイの上端を反転の基準にする
        let flipReference = NSScreen.screens.first?.frame.maxY ?? 0
        let cocoa = NSPoint(x: point.x, y: flipReference - point.y)

        // hotSpot は画像左上からの座標（y は下向き）。
        // 画像左上 = (originX, originY + scaledHeight) なので、そこから逆算する。
        return NSPoint(
            x: cocoa.x - hotSpot.x * scale,
            y: cocoa.y + hotSpot.y * scale - scaledSize.height)
    }

    /// 実カーソルを隠す。すでに隠していれば何もしない。
    ///
    /// カーソルの表示状態はプロセス単位で参照カウント管理されるため、
    /// 隠しっぱなしで終了してもプロセス終了時にシステムが復帰させる。
    /// とはいえ二重に隠すと戻すのに 2 回必要になるので、フラグでバランスを取る。
    private func hideSystemCursor() {
        guard !didHideSystemCursor else { return }
        // バックグラウンドのままでも隠せるようにする（初回のみ実際に処理が走る）
        _ = BackgroundCursorControl.isEnabled
        didHideSystemCursor = true
        CGDisplayHideCursor(CGMainDisplayID())
    }

    private func showSystemCursor() {
        guard didHideSystemCursor else { return }
        didHideSystemCursor = false
        CGDisplayShowCursor(CGMainDisplayID())
    }

    @objc private func beginFadeOut() {
        dismissTimer = nil
        guard let window else { return }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeDuration
            window.animator().alphaValue = 0
        }

        // runAnimationGroup の completionHandler は @Sendable なので、
        // そこから MainActor 隔離のプロパティには触れない。
        // 後始末はタイマーで MainActor 上に戻してから行う。
        let timer = Timer(
            timeInterval: fadeDuration,
            target: self,
            selector: #selector(closeWindow),
            userInfo: nil,
            repeats: false)
        RunLoop.main.add(timer, forMode: .common)
        dismissTimer = timer
    }

    @objc private func closeWindow() {
        dismissTimer = nil
        window?.orderOut(nil)
        window = nil
        showSystemCursor()
    }
}
