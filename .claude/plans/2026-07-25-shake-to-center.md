# ore-no-mouse-shake 実装プラン

> **実装者向け:** このプランは subagent-driven-development または手動実行で消化する。step は `- [ ]` チェックボックスで track する。

**Goal:** マウスを任意の方向に素早く振ると、カーソルをメインディスプレイ（またはカーソルのいるディスプレイ）の中央へワープさせる macOS メニューバー常駐アプリを作る。

**Architecture:** 検出ロジックを副作用ゼロの純粋ライブラリ `ShakeDetection` に隔離し、CGEventTap / CoreGraphics / AppKit を使う層を `MouseShakeKit` に置く。実行ターゲットは `main.swift` のみの薄い殻にする。進行方向の折り返し角で判定するため、水平・垂直・斜めが同一コードパスで発火する。

**Tech Stack:** Swift 6 (swift-tools-version 6.0) / SwiftPM / swift-testing / CoreGraphics (CGEventTap, CGWarpMouseCursorPosition) / AppKit (NSStatusItem) / ApplicationServices (AXIsProcessTrustedWithOptions)

## Global Constraints

### Spec 由来 (spec から逐語コピー)

- 配布形態はメニューバー常駐 `.app`（`LSUIElement=true`、Dock に出さない）
- `ShakeDetection` は AppKit/CoreGraphics 非依存、副作用なし
- 感度プリセット（逐語）:

  | | 反転回数 | 時間窓 | 最小ストローク | 折り返し角の下限 | クールダウン |
  |---|---|---|---|---|---|
  | Low（鈍い） | 5 | 400ms | 60px | 150° | 1.0s |
  | Medium（既定） | 4 | 450ms | 40px | 135° | 1.0s |
  | High（敏感） | 3 | 500ms | 25px | 120° | 1.0s |

- タップは **listenOnly** で張る
- 購読対象は `mouseMoved` と 3 種の `*MouseDragged`（left/right/other）
- `kCGEventTapDisabledByTimeout` を受け取ったら `CGEvent.tapEnable` で張り直す
- **NSScreen は一切使わない**（左上原点の CG 座標系に統一）
- ワープは `CGWarpMouseCursorPosition` の直後に `CGAssociateMouseAndMouseCursorPosition(1)` を呼ぶ
- 注入する時刻は単調増加の経過秒数（`TimeInterval`）。壁時計時刻ではない
- Enabled をオフにしたときはタップ自体を破棄する
- 権限未付与時はメニューバーアイコンに警告を出す（silent skip しない）
- `CFBundleIdentifier=com.trapple.ore-no-mouse-shake`
- v1 スコープ外: ログイン時自動起動 / 設定ウィンドウ / 相対マウス入力アプリの自動除外 / グローバルショートカット

### PJ 恒久ルール (CLAUDE.md / `.claude/rules/` 由来)

- 日本語でコメント・ドキュメントを書く
- Fail Fast: silent skip しない。エラー状態はメニューバー上で可視化する
- `git -C <dir> ...` を使い、`cd` でカレントディレクトリを変更しない
- 外部プロセス起動には timeout を設定する
- 小さくイテレーションを回す（全件処理の前にサンプル検証）

### 運用前提 (brainstorming で確定した実装方式)

- 隔離方式: **branch のみ**（worktree なし）
- ブランチ: `feat/shake-to-center`（作成済み。spec は commit 済み）
- 並列方式: **直列**（このセッションで Task 1 から順に消化）
- リポジトリ: `/Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`
- `main` には空の初期コミット `chore: initial commit` のみが存在する

### spec からの逸脱（1 点、意図的）

spec のパッケージ構成は実行ターゲット `Sources/OreNoMouseShake/` に検出以外の全コードを置く形だったが、**SPM は実行ターゲットにテストを書けない**。`Preferences` や時刻変換のような、テストする価値があるがアプリ側にあるコードが検証不能になる。

そこで実行ターゲットを `main.swift` だけの薄い殻にし、本体を **ライブラリターゲット `MouseShakeKit`** に移す。責務の分割は spec のコンポーネント表どおりで、置き場所だけが変わる。

```
Sources/
  ShakeDetection/         # 純粋ロジック（spec どおり）
  MouseShakeKit/          # spec の OreNoMouseShake 相当。ライブラリ化してテスト可能に
  ore-no-mouse-shake/     # main.swift のみ
Tests/
  ShakeDetectionTests/
  MouseShakeKitTests/
```

### 実装上の既知の落とし穴（検証済み）

このプランを書く前に実機で検証した結果、以下 2 点は**そのまま書くと壊れる**ことを確認済み。各タスクで対処する。

1. **mach timebase は 1:1 ではない。** 検証機では `numer=125, denom=3`。`Double(event.timestamp) / 1e9` という素直な変換は約 41.7 倍ずれ、450ms の時間窓が実質 10.8ms になって検出が一切成立しなくなる。Task 7 の `MonotonicClock` で正しく変換する。
2. **`kAXTrustedCheckOptionPrompt` は Swift 6 でコンパイルエラーになる。** グローバル `var` のため "not concurrency-safe because it involves shared mutable state" となる。リテラル `"AXTrustedCheckOptionPrompt"` を使う（Task 9）。
3. **`MainActor.assumeIsolated` に `self` を渡すと Swift 6 で弾かれる。** イベントタップのコールバックから `MainActor.assumeIsolated { self.onMouseMove(move) }` と書くと `sending 'self' risks causing data races` になる。ハンドラだけをローカル変数に取り出してからクロージャに渡す（Task 8）。
4. **ブロック版 `Timer.scheduledTimer` は `@Sendable` クロージャを要求する。** `@MainActor` クラスの `self` を弱参照で捕まえると並行性チェックに引っかかる。`Timer(timeInterval:target:selector:...)` の target/selector 版を使い、クラスを `NSObject` 派生にする（Task 9）。

上記 3・4 を含む Task 8〜11 のコードは、実際に `swift build` を通して `Build complete!`（警告ゼロ）になることを確認済み。

---

## Task 1: パッケージ scaffolding と Vector2

**Files:**
- Create: `Package.swift`
- Create: `Sources/ShakeDetection/Vector2.swift`
- Create: `.gitignore`
- Test: `Tests/ShakeDetectionTests/Vector2Tests.swift`

**Interfaces:**
- Produces: `Vector2` (`init(x:y:)`, `.zero`, `.length`, `.isEffectivelyZero`, `normalized() -> Vector2?`, `dot(_:) -> Double`, `+`, `cosAngle(to:) -> Double?`)

- [ ] **Step 1: 失敗するテストを書く**

`Tests/ShakeDetectionTests/Vector2Tests.swift`:

```swift
import Testing
@testable import ShakeDetection

@Suite("Vector2")
struct Vector2Tests {
    @Test("length はユークリッド距離")
    func lengthIsEuclidean() {
        #expect(Vector2(x: 3, y: 4).length == 5)
    }

    @Test("零ベクトルは正規化できない")
    func zeroVectorHasNoDirection() {
        #expect(Vector2.zero.normalized() == nil)
        #expect(Vector2.zero.isEffectivelyZero)
    }

    @Test("同方向の cos は 1、逆方向は -1、直交は 0")
    func cosAngleCoversBasicDirections() {
        let right = Vector2(x: 10, y: 0)
        #expect(abs(right.cosAngle(to: Vector2(x: 5, y: 0))! - 1) < 1e-9)
        #expect(abs(right.cosAngle(to: Vector2(x: -5, y: 0))! + 1) < 1e-9)
        #expect(abs(right.cosAngle(to: Vector2(x: 0, y: 7))!) < 1e-9)
    }

    @Test("零ベクトルとの cos は nil")
    func cosAngleWithZeroIsNil() {
        #expect(Vector2(x: 1, y: 1).cosAngle(to: .zero) == nil)
    }

    @Test("加算は成分ごと")
    func additionIsComponentwise() {
        #expect(Vector2(x: 1, y: 2) + Vector2(x: 3, y: 4) == Vector2(x: 4, y: 6))
    }
}
```

- [ ] **Step 2: 実行して失敗を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: FAIL（`Package.swift` が存在しないため `error: could not find Package.swift`）

- [ ] **Step 3: 最小実装**

`Package.swift`:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ore-no-mouse-shake",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "ShakeDetection"),
        .testTarget(name: "ShakeDetectionTests", dependencies: ["ShakeDetection"]),
    ]
)
```

`Sources/ShakeDetection/Vector2.swift`:

```swift
/// 2 次元ベクトル。CoreGraphics に依存しないよう独自に持つ。
public struct Vector2: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vector2(x: 0, y: 0)

    public var length: Double { (x * x + y * y).squareRoot() }

    /// 浮動小数の誤差を考慮した零判定。
    public var isEffectivelyZero: Bool { length < 1e-9 }

    /// 単位ベクトル。零ベクトルには方向がないので nil を返す。
    public func normalized() -> Vector2? {
        let len = length
        guard len >= 1e-9 else { return nil }
        return Vector2(x: x / len, y: y / len)
    }

    public func dot(_ other: Vector2) -> Double { x * other.x + y * other.y }

    public static func + (lhs: Vector2, rhs: Vector2) -> Vector2 {
        Vector2(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    /// 2 ベクトルのなす角の cos。どちらかが零ベクトルなら nil。
    /// 誤差で ±1 をわずかに超えることがあるのでクランプする。
    public func cosAngle(to other: Vector2) -> Double? {
        guard let a = normalized(), let b = other.normalized() else { return nil }
        return min(1, max(-1, a.dot(b)))
    }
}
```

`.gitignore`:

```
.build/
.swiftpm/
*.xcodeproj
dist/
.DS_Store
```

- [ ] **Step 4: 実行して通過を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: PASS（`Test run with 5 tests in 1 suite passed`）

- [ ] **Step 5: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Package.swift .gitignore Sources/ShakeDetection/Vector2.swift Tests/ShakeDetectionTests/Vector2Tests.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(detection): SPM パッケージと Vector2 を追加"
```

---

## Task 2: Sensitivity と DetectionParameters

**Files:**
- Create: `Sources/ShakeDetection/Sensitivity.swift`
- Test: `Tests/ShakeDetectionTests/SensitivityTests.swift`

**Interfaces:**
- Consumes: なし
- Produces: `Sensitivity` (`.low`/`.medium`/`.high`, `.default`, `.parameters`), `DetectionParameters` (`requiredReversals: Int`, `timeWindow: TimeInterval`, `minStrokeDistance: Double`, `reversalAngleDegrees: Double`, `cooldown: TimeInterval`, `reversalCosThreshold: Double`)

- [ ] **Step 1: 失敗するテストを書く**

`Tests/ShakeDetectionTests/SensitivityTests.swift`:

```swift
import Foundation
import Testing
@testable import ShakeDetection

@Suite("Sensitivity")
struct SensitivityTests {
    @Test("既定は medium")
    func defaultIsMedium() {
        #expect(Sensitivity.default == .medium)
    }

    @Test("プリセットは spec の表どおり")
    func presetsMatchSpec() {
        #expect(Sensitivity.low.parameters == DetectionParameters(
            requiredReversals: 5, timeWindow: 0.400, minStrokeDistance: 60,
            reversalAngleDegrees: 150, cooldown: 1.0))
        #expect(Sensitivity.medium.parameters == DetectionParameters(
            requiredReversals: 4, timeWindow: 0.450, minStrokeDistance: 40,
            reversalAngleDegrees: 135, cooldown: 1.0))
        #expect(Sensitivity.high.parameters == DetectionParameters(
            requiredReversals: 3, timeWindow: 0.500, minStrokeDistance: 25,
            reversalAngleDegrees: 120, cooldown: 1.0))
    }

    @Test("感度が上がるほど条件が緩む")
    func higherSensitivityIsEasierToTrigger() {
        let low = Sensitivity.low.parameters
        let high = Sensitivity.high.parameters
        #expect(high.requiredReversals < low.requiredReversals)
        #expect(high.timeWindow > low.timeWindow)
        #expect(high.minStrokeDistance < low.minStrokeDistance)
        // 折り返し角の下限が小さいほど、浅い折り返しでも反転とみなす
        #expect(high.reversalAngleDegrees < low.reversalAngleDegrees)
        #expect(high.reversalCosThreshold > low.reversalCosThreshold)
    }

    @Test("reversalCosThreshold は角度の cos")
    func cosThresholdMatchesAngle() {
        #expect(abs(Sensitivity.medium.parameters.reversalCosThreshold - cos(135 * .pi / 180)) < 1e-12)
    }

    @Test("rawValue で往復できる")
    func roundTripsThroughRawValue() {
        for s in Sensitivity.allCases {
            #expect(Sensitivity(rawValue: s.rawValue) == s)
        }
    }
}
```

- [ ] **Step 2: 実行して失敗を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: FAIL（`cannot find 'Sensitivity' in scope`）

- [ ] **Step 3: 最小実装**

`Sources/ShakeDetection/Sensitivity.swift`:

```swift
import Foundation

/// 検出パラメータ一式。感度プリセットから導出される。
public struct DetectionParameters: Equatable, Sendable {
    /// 時間窓内に必要な反転回数。
    public var requiredReversals: Int
    /// 反転を数える時間窓（秒）。
    public var timeWindow: TimeInterval
    /// 反転として認めるストロークの最小累積距離（px）。手ブレ棄却に使う。
    public var minStrokeDistance: Double
    /// 「折り返した」とみなす方向転換角の下限（度）。円運動の棄却に使う。
    public var reversalAngleDegrees: Double
    /// 検出後、次の判定を止める時間（秒）。
    public var cooldown: TimeInterval

    public init(
        requiredReversals: Int,
        timeWindow: TimeInterval,
        minStrokeDistance: Double,
        reversalAngleDegrees: Double,
        cooldown: TimeInterval
    ) {
        self.requiredReversals = requiredReversals
        self.timeWindow = timeWindow
        self.minStrokeDistance = minStrokeDistance
        self.reversalAngleDegrees = reversalAngleDegrees
        self.cooldown = cooldown
    }

    /// 折り返し判定に使う cos 閾値。ストローク方向との cos がこれを下回ったら折り返し。
    public var reversalCosThreshold: Double {
        cos(reversalAngleDegrees * .pi / 180)
    }
}

/// 感度プリセット。メニューから 3 段階で選ぶ。
public enum Sensitivity: String, CaseIterable, Sendable {
    case low
    case medium
    case high

    public static let `default` = Sensitivity.medium

    public var parameters: DetectionParameters {
        switch self {
        case .low:
            DetectionParameters(
                requiredReversals: 5, timeWindow: 0.400, minStrokeDistance: 60,
                reversalAngleDegrees: 150, cooldown: 1.0)
        case .medium:
            DetectionParameters(
                requiredReversals: 4, timeWindow: 0.450, minStrokeDistance: 40,
                reversalAngleDegrees: 135, cooldown: 1.0)
        case .high:
            DetectionParameters(
                requiredReversals: 3, timeWindow: 0.500, minStrokeDistance: 25,
                reversalAngleDegrees: 120, cooldown: 1.0)
        }
    }
}
```

- [ ] **Step 4: 実行して通過を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: PASS（10 tests）

- [ ] **Step 5: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Sources/ShakeDetection/Sensitivity.swift Tests/ShakeDetectionTests/SensitivityTests.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(detection): 感度プリセットと検出パラメータを追加"
```

---

## Task 3: ShakeDetector の骨格（反転カウント・時間窓・クールダウン）

このタスクでは折り返しを「内積が負（90度超）」で判定する素朴な実装にする。棄却条件（最小ストローク距離・折り返し角の下限）は Task 4 で導入する。

**Files:**
- Create: `Sources/ShakeDetection/ShakeDetector.swift`
- Create: `Tests/ShakeDetectionTests/ShakeEventFixtures.swift`
- Test: `Tests/ShakeDetectionTests/ShakeDetectorTests.swift`

**Interfaces:**
- Consumes: `Vector2`, `Sensitivity`, `DetectionParameters`
- Produces: `ShakeDetector` (`init(sensitivity:)`, `var sensitivity: Sensitivity`, `mutating func feed(delta: Vector2, at: TimeInterval) -> Bool`, `mutating func reset()`)
- Produces (テスト用): `shakeEvents(angleDegrees:strokes:strokeLength:samplesPerStroke:interval:start:perpendicularNoise:) -> [(delta: Vector2, time: TimeInterval)]`

- [ ] **Step 1: 失敗するテストを書く**

`Tests/ShakeDetectionTests/ShakeEventFixtures.swift`:

```swift
import Foundation
import ShakeDetection

/// 指定方向への往復シェイクを合成する。
///
/// - Parameters:
///   - angleDegrees: 振る方向。0=水平、90=垂直、45=斜め。
///   - strokes: 片道ストローク数。反転回数は strokes - 1 になる。
///   - strokeLength: 1 ストロークの移動距離（px）。
///   - samplesPerStroke: 1 ストロークを何イベントに分割するか。
///   - interval: イベント間隔（秒）。
///   - perpendicularNoise: 進行方向と直交する向きに乗せる決定論的なノイズ振幅（px）。
///     完全な直線往復だと折り返し角が常に 180 度になり、角度閾値のテストが素通りするため。
func shakeEvents(
    angleDegrees: Double,
    strokes: Int,
    strokeLength: Double,
    samplesPerStroke: Int = 4,
    interval: TimeInterval = 0.03,
    start: TimeInterval = 0,
    perpendicularNoise: Double = 0
) -> [(delta: Vector2, time: TimeInterval)] {
    let radians = angleDegrees * .pi / 180
    let direction = Vector2(x: cos(radians), y: sin(radians))
    let perpendicular = Vector2(x: -direction.y, y: direction.x)
    let step = strokeLength / Double(samplesPerStroke)

    var events: [(delta: Vector2, time: TimeInterval)] = []
    var time = start
    var index = 0

    for stroke in 0..<strokes {
        let sign: Double = stroke.isMultiple(of: 2) ? 1 : -1
        for _ in 0..<samplesPerStroke {
            // 乱数を使わず決定論的に揺らす（テストの再現性のため）
            let noise = perpendicularNoise * sin(Double(index) * 1.7)
            let delta = Vector2(
                x: direction.x * step * sign + perpendicular.x * noise,
                y: direction.y * step * sign + perpendicular.y * noise
            )
            events.append((delta, time))
            time += interval
            index += 1
        }
    }
    return events
}

/// 円軌道の移動イベントを合成する。誤爆しないことの確認に使う。
func circleEvents(
    radius: Double,
    turns: Double,
    samples: Int,
    interval: TimeInterval,
    start: TimeInterval = 0
) -> [(delta: Vector2, time: TimeInterval)] {
    func position(_ i: Int) -> Vector2 {
        let theta = 2 * .pi * turns * Double(i) / Double(samples)
        return Vector2(x: radius * cos(theta), y: radius * sin(theta))
    }

    var events: [(delta: Vector2, time: TimeInterval)] = []
    for i in 1...samples {
        let previous = position(i - 1)
        let current = position(i)
        let delta = Vector2(x: current.x - previous.x, y: current.y - previous.y)
        events.append((delta, start + Double(i) * interval))
    }
    return events
}

/// イベント列を流して、最初に検出が成立したインデックスを返す。成立しなければ nil。
func firstDetectionIndex(
    _ events: [(delta: Vector2, time: TimeInterval)],
    sensitivity: Sensitivity = .default
) -> Int? {
    var detector = ShakeDetector(sensitivity: sensitivity)
    for (index, event) in events.enumerated() {
        if detector.feed(delta: event.delta, at: event.time) {
            return index
        }
    }
    return nil
}
```

`Tests/ShakeDetectionTests/ShakeDetectorTests.swift`:

```swift
import Foundation
import Testing
@testable import ShakeDetection

@Suite("ShakeDetector の骨格")
struct ShakeDetectorSkeletonTests {
    @Test("十分な往復で成立する")
    func detectsSufficientShake() {
        let events = shakeEvents(angleDegrees: 0, strokes: 6, strokeLength: 60)
        #expect(firstDetectionIndex(events) != nil)
    }

    @Test("反転が足りなければ成立しない")
    func rejectsTooFewReversals() {
        // medium は 4 反転必要。3 ストローク = 2 反転。
        let events = shakeEvents(angleDegrees: 0, strokes: 3, strokeLength: 60)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("反転が時間窓の外に散っていれば成立しない")
    func rejectsSlowShake() {
        // interval を大きくして 1 ストローク 0.8 秒にする。窓は 450ms。
        let events = shakeEvents(angleDegrees: 0, strokes: 8, strokeLength: 60, interval: 0.2)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("一直線の移動では成立しない")
    func rejectsStraightMove() {
        let events = shakeEvents(angleDegrees: 0, strokes: 1, strokeLength: 600, samplesPerStroke: 40)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("成立直後はクールダウンで再発火しない")
    func doesNotRefireDuringCooldown() {
        var detector = ShakeDetector(sensitivity: .medium)
        let first = shakeEvents(angleDegrees: 0, strokes: 6, strokeLength: 60)
        var detections = 0
        for event in first where detector.feed(delta: event.delta, at: event.time) {
            detections += 1
        }
        #expect(detections == 1)

        // 直後（クールダウン 1.0 秒の内側）に同じ振りを流しても発火しない
        let duringCooldown = shakeEvents(
            angleDegrees: 0, strokes: 6, strokeLength: 60, start: first.last!.time + 0.05)
        for event in duringCooldown {
            #expect(detector.feed(delta: event.delta, at: event.time) == false)
        }
    }

    @Test("クールダウン明けは再び成立する")
    func refiresAfterCooldown() {
        var detector = ShakeDetector(sensitivity: .medium)
        let first = shakeEvents(angleDegrees: 0, strokes: 6, strokeLength: 60)
        for event in first { _ = detector.feed(delta: event.delta, at: event.time) }

        let afterCooldown = shakeEvents(
            angleDegrees: 0, strokes: 6, strokeLength: 60, start: first.last!.time + 1.5)
        var detected = false
        for event in afterCooldown where detector.feed(delta: event.delta, at: event.time) {
            detected = true
        }
        #expect(detected)
    }

    @Test("零ベクトルは無視される")
    func ignoresZeroDelta() {
        var detector = ShakeDetector(sensitivity: .medium)
        #expect(detector.feed(delta: .zero, at: 0) == false)
        #expect(detector.feed(delta: .zero, at: 1) == false)
    }

    @Test("感度を変えると状態がリセットされる")
    func changingSensitivityResetsState() {
        var detector = ShakeDetector(sensitivity: .medium)
        let events = shakeEvents(angleDegrees: 0, strokes: 4, strokeLength: 60)
        for event in events { _ = detector.feed(delta: event.delta, at: event.time) }

        detector.sensitivity = .high
        // リセット済みなので、残り 2 ストローク（1 反転）では成立しない
        let tail = shakeEvents(
            angleDegrees: 0, strokes: 2, strokeLength: 60, start: events.last!.time + 0.03)
        for event in tail {
            #expect(detector.feed(delta: event.delta, at: event.time) == false)
        }
    }
}
```

- [ ] **Step 2: 実行して失敗を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: FAIL（`cannot find 'ShakeDetector' in scope`）

- [ ] **Step 3: 最小実装**

`Sources/ShakeDetection/ShakeDetector.swift`:

```swift
import Foundation

/// マウスの移動ベクトル列からシェイク動作を検出する状態機械。
///
/// 時計を持たず、時刻は呼び出し側が単調増加の経過秒数として渡す。
/// これによりテストで任意の時系列を即座に合成できる。
public struct ShakeDetector: Sendable {
    /// 感度。変更すると検出途中の状態はリセットされる。
    public var sensitivity: Sensitivity {
        didSet { reset() }
    }

    /// 現在のストロークの累積移動ベクトル。
    private var strokeVector: Vector2 = .zero
    /// 時間窓内に観測した反転の時刻。
    private var reversalTimestamps: [TimeInterval] = []
    /// この時刻までは判定を止める。
    private var cooldownUntil: TimeInterval = -.infinity

    public init(sensitivity: Sensitivity = .default) {
        self.sensitivity = sensitivity
    }

    /// ストロークと反転履歴を捨てる。クールダウンは保持する。
    public mutating func reset() {
        strokeVector = .zero
        reversalTimestamps.removeAll(keepingCapacity: true)
    }

    /// マウス移動を 1 件与える。シェイクが成立したら true。
    public mutating func feed(delta: Vector2, at time: TimeInterval) -> Bool {
        let parameters = sensitivity.parameters

        guard time >= cooldownUntil else { return false }
        guard !delta.isEffectivelyZero else { return false }

        if strokeVector.isEffectivelyZero {
            strokeVector = delta
            return false
        }

        if let cosine = strokeVector.cosAngle(to: delta), cosine < 0 {
            // 進行方向が折り返した
            reversalTimestamps.append(time)
            strokeVector = delta
        } else {
            strokeVector = strokeVector + delta
        }

        reversalTimestamps.removeAll { time - $0 > parameters.timeWindow }

        if reversalTimestamps.count >= parameters.requiredReversals {
            cooldownUntil = time + parameters.cooldown
            reset()
            return true
        }
        return false
    }
}
```

- [ ] **Step 4: 実行して通過を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: PASS（18 tests）

- [ ] **Step 5: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Sources/ShakeDetection/ShakeDetector.swift Tests/ShakeDetectionTests/ShakeEventFixtures.swift Tests/ShakeDetectionTests/ShakeDetectorTests.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(detection): 反転カウントによるシェイク検出の骨格を追加"
```

---

## Task 4: 棄却条件（最小ストローク・折り返し角）と方向不変性

Task 3 の素朴な「内積が負なら折り返し」を、spec のパラメータを使う判定に置き換える。これにより手ブレと円運動が弾かれ、任意方向で等しく発火することを保証する。

**Files:**
- Modify: `Sources/ShakeDetection/ShakeDetector.swift`
- Test: `Tests/ShakeDetectionTests/ShakeRejectionTests.swift`

**Interfaces:**
- Consumes: `ShakeDetector.feed(delta:at:)`, `DetectionParameters.minStrokeDistance`, `DetectionParameters.reversalCosThreshold`, `shakeEvents(...)`, `circleEvents(...)`, `firstDetectionIndex(_:sensitivity:)`
- Produces: 変更なし（public API は Task 3 と同一）

- [ ] **Step 1: 失敗するテストを書く**

`Tests/ShakeDetectionTests/ShakeRejectionTests.swift`:

```swift
import Foundation
import Testing
@testable import ShakeDetection

@Suite("方向不変性と棄却条件")
struct ShakeRejectionTests {
    @Test("水平・斜め・垂直で同じ振りが同じタイミングで成立する", arguments: [0.0, 45.0, 90.0, 135.0, 180.0, 270.0])
    func detectionIsDirectionInvariant(angle: Double) {
        let baseline = firstDetectionIndex(
            shakeEvents(angleDegrees: 0, strokes: 6, strokeLength: 60, perpendicularNoise: 3))
        let rotated = firstDetectionIndex(
            shakeEvents(angleDegrees: angle, strokes: 6, strokeLength: 60, perpendicularNoise: 3))

        #expect(baseline != nil)
        #expect(rotated == baseline)
    }

    @Test("最小ストローク未満の手ブレは何回続いても成立しない", arguments: [0.0, 45.0, 90.0])
    func rejectsJitter(angle: Double) {
        // medium の minStrokeDistance は 40px。20px の往復を 40 ストローク流す。
        let events = shakeEvents(
            angleDegrees: angle, strokes: 40, strokeLength: 20, samplesPerStroke: 2, interval: 0.008)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("円を描く動きでは成立しない")
    func rejectsCircularMotion() {
        // 折り返し角 135 度は円弧 270 度ごとに 1 反転しか生まない。
        // 2 周 = 720 度 なので反転は 2 回どまりで、必要な 4 回に届かない。
        let events = circleEvents(radius: 100, turns: 2, samples: 200, interval: 0.003)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("十分大きい円でも周回数が足りなければ成立しない")
    func rejectsLargeCircle() {
        let events = circleEvents(radius: 300, turns: 1.5, samples: 150, interval: 0.004)
        #expect(firstDetectionIndex(events) == nil)
    }

    @Test("感度 high は low より少ない往復で成立する")
    func highSensitivityTriggersEarlier() {
        // low は 400ms の窓に 5 反転を要求する。1 ストローク 0.12 秒（interval 0.03）だと
        // 窓に最大 4 反転しか入らず low が永久に成立しないため、
        // 意図的に速い振り（interval 0.015 = 1 ストローク 0.06 秒）を与える。
        // ストローク長も low の最小 60px を満たす 70px にする。
        let events = shakeEvents(angleDegrees: 0, strokes: 8, strokeLength: 70, interval: 0.015)
        let high = firstDetectionIndex(events, sensitivity: .high)
        let low = firstDetectionIndex(events, sensitivity: .low)
        #expect(high != nil)
        #expect(low != nil)
        #expect(high! < low!)
    }

    @Test("感度 low は最小ストローク 60px 未満の振りを弾く")
    func lowSensitivityRejectsShortStrokes() {
        let events = shakeEvents(angleDegrees: 30, strokes: 12, strokeLength: 45)
        #expect(firstDetectionIndex(events, sensitivity: .low) == nil)
        // 同じ振りでも high（最小 25px）なら成立する
        #expect(firstDetectionIndex(events, sensitivity: .high) != nil)
    }
}
```

- [ ] **Step 2: 実行して失敗を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: FAIL。`rejectsJitter` と `rejectsCircularMotion` が失敗する（Task 3 の実装は 90 度超をすべて反転として数え、ストローク長も見ないため）。

- [ ] **Step 3: 最小実装**

`Sources/ShakeDetection/ShakeDetector.swift` の `feed(delta:at:)` にある折り返し判定ブロックを差し替える。

変更前:

```swift
        if let cosine = strokeVector.cosAngle(to: delta), cosine < 0 {
            // 進行方向が折り返した
            reversalTimestamps.append(time)
            strokeVector = delta
        } else {
            strokeVector = strokeVector + delta
        }
```

変更後:

```swift
        if let cosine = strokeVector.cosAngle(to: delta), cosine < parameters.reversalCosThreshold {
            // 進行方向が閾値を超えて折り返した。
            // 直前ストロークが十分な長さを持つときだけ反転として数える。
            // これがないと、ゆっくりした通常操作の微細な揺れで反転が積み上がって暴発する。
            if strokeVector.length >= parameters.minStrokeDistance {
                reversalTimestamps.append(time)
            }
            strokeVector = delta
        } else {
            strokeVector = strokeVector + delta
        }
```

- [ ] **Step 4: 実行して通過を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: PASS（失敗 0 件。Task 3 の 8 テストも引き続き通ること）

- [ ] **Step 5: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Sources/ShakeDetection/ShakeDetector.swift Tests/ShakeDetectionTests/ShakeRejectionTests.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(detection): 手ブレと円運動を弾く棄却条件を追加"
```

---

## Task 5: ワープ先解決

ワープ先の算出を純粋関数として `ShakeDetection` に置く。CoreGraphics の矩形を受け取らず独自の `DisplayRect` を使うことで、複数ディスプレイ構成をテストで再現できる。

**Files:**
- Create: `Sources/ShakeDetection/WarpTarget.swift`
- Test: `Tests/ShakeDetectionTests/WarpTargetTests.swift`

**Interfaces:**
- Consumes: `Vector2`
- Produces: `DisplayRect` (`init(x:y:width:height:)`, `.center`, `contains(_:)`), `WarpTarget` (`.mainDisplayCenter`/`.currentDisplayCenter`, `.default`), `resolveWarpPoint(target:cursor:mainDisplay:displays:) -> Vector2`

- [ ] **Step 1: 失敗するテストを書く**

`Tests/ShakeDetectionTests/WarpTargetTests.swift`:

```swift
import Testing
@testable import ShakeDetection

@Suite("ワープ先の解決")
struct WarpTargetTests {
    // 左上原点の CG 座標系。メインの右隣に副ディスプレイを置いた構成。
    let main = DisplayRect(x: 0, y: 0, width: 1920, height: 1080)
    let secondary = DisplayRect(x: 1920, y: 0, width: 2560, height: 1440)

    @Test("既定はメインディスプレイ中央")
    func defaultTargetIsMain() {
        #expect(WarpTarget.default == .mainDisplayCenter)
    }

    @Test("矩形の中心を返す")
    func centerIsMidpoint() {
        #expect(main.center == Vector2(x: 960, y: 540))
        #expect(secondary.center == Vector2(x: 3200, y: 720))
    }

    @Test("contains は左上を含み右下を含まない")
    func containsIsHalfOpen() {
        #expect(main.contains(Vector2(x: 0, y: 0)))
        #expect(main.contains(Vector2(x: 1919, y: 1079)))
        #expect(!main.contains(Vector2(x: 1920, y: 540)))
        #expect(secondary.contains(Vector2(x: 1920, y: 540)))
    }

    @Test("メイン固定モードはカーソル位置を無視する")
    func mainModeIgnoresCursor() {
        let point = resolveWarpPoint(
            target: .mainDisplayCenter,
            cursor: Vector2(x: 3000, y: 900),
            mainDisplay: main,
            displays: [main, secondary])
        #expect(point == main.center)
    }

    @Test("カレントモードはカーソルのいるディスプレイの中央")
    func currentModePicksContainingDisplay() {
        let point = resolveWarpPoint(
            target: .currentDisplayCenter,
            cursor: Vector2(x: 3000, y: 900),
            mainDisplay: main,
            displays: [main, secondary])
        #expect(point == secondary.center)
    }

    @Test("どのディスプレイにも属さないカーソルはメインへフォールバック")
    func currentModeFallsBackToMain() {
        let point = resolveWarpPoint(
            target: .currentDisplayCenter,
            cursor: Vector2(x: -500, y: -500),
            mainDisplay: main,
            displays: [main, secondary])
        #expect(point == main.center)
    }

    @Test("ディスプレイ一覧が空でもメインへフォールバック")
    func emptyDisplayListFallsBackToMain() {
        let point = resolveWarpPoint(
            target: .currentDisplayCenter,
            cursor: Vector2(x: 100, y: 100),
            mainDisplay: main,
            displays: [])
        #expect(point == main.center)
    }

    @Test("rawValue で往復できる")
    func roundTripsThroughRawValue() {
        for target in WarpTarget.allCases {
            #expect(WarpTarget(rawValue: target.rawValue) == target)
        }
    }
}
```

- [ ] **Step 2: 実行して失敗を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: FAIL（`cannot find 'DisplayRect' in scope`）

- [ ] **Step 3: 最小実装**

`Sources/ShakeDetection/WarpTarget.swift`:

```swift
/// ディスプレイの矩形。左上原点の CG 座標系で扱う。
/// CoreGraphics に依存しないよう独自に持ち、アプリ側で CGRect から変換する。
public struct DisplayRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var center: Vector2 {
        Vector2(x: x + width / 2, y: y + height / 2)
    }

    /// 左上を含み右下を含まない半開区間で判定する。
    /// 隣接するディスプレイの境界上の点が両方に属さないようにするため。
    public func contains(_ point: Vector2) -> Bool {
        point.x >= x && point.x < x + width && point.y >= y && point.y < y + height
    }
}

/// カーソルのワープ先。
public enum WarpTarget: String, CaseIterable, Sendable {
    /// 常にメインディスプレイの中央へ。
    case mainDisplayCenter
    /// カーソルが今いるディスプレイの中央へ。
    case currentDisplayCenter

    public static let `default` = WarpTarget.mainDisplayCenter
}

/// ワープ先の座標を決める。
/// カレントモードでどのディスプレイにも属さない場合はメインへフォールバックする
/// （ディスプレイ構成の変更中などに起こりうる）。
public func resolveWarpPoint(
    target: WarpTarget,
    cursor: Vector2,
    mainDisplay: DisplayRect,
    displays: [DisplayRect]
) -> Vector2 {
    switch target {
    case .mainDisplayCenter:
        mainDisplay.center
    case .currentDisplayCenter:
        displays.first { $0.contains(cursor) }?.center ?? mainDisplay.center
    }
}
```

- [ ] **Step 4: 実行して通過を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: PASS（失敗 0 件）

- [ ] **Step 5: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Sources/ShakeDetection/WarpTarget.swift Tests/ShakeDetectionTests/WarpTargetTests.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(detection): ワープ先の解決ロジックを追加"
```

---

## Task 6: MouseShakeKit ターゲットと Preferences

**Files:**
- Modify: `Package.swift`
- Create: `Sources/MouseShakeKit/Preferences.swift`
- Test: `Tests/MouseShakeKitTests/PreferencesTests.swift`

**Interfaces:**
- Consumes: `Sensitivity`, `WarpTarget`
- Produces: `Preferences` (`init(defaults:)`, `var isEnabled: Bool`, `var warpTarget: WarpTarget`, `var sensitivity: Sensitivity`)

- [ ] **Step 1: 失敗するテストを書く**

`Tests/MouseShakeKitTests/PreferencesTests.swift`:

```swift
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
```

- [ ] **Step 2: 実行して失敗を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: FAIL（`no such module 'MouseShakeKit'`）

- [ ] **Step 3: 最小実装**

`Package.swift` を差し替える:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ore-no-mouse-shake",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "ore-no-mouse-shake", targets: ["OreNoMouseShakeApp"]),
    ],
    targets: [
        .target(name: "ShakeDetection"),
        .target(name: "MouseShakeKit", dependencies: ["ShakeDetection"]),
        .executableTarget(name: "OreNoMouseShakeApp", dependencies: ["MouseShakeKit"]),
        .testTarget(name: "ShakeDetectionTests", dependencies: ["ShakeDetection"]),
        .testTarget(name: "MouseShakeKitTests", dependencies: ["MouseShakeKit"]),
    ]
)
```

`Sources/MouseShakeKit/Preferences.swift`:

```swift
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
```

`Sources/OreNoMouseShakeApp/main.swift`（ビルドを通すための仮置き。Task 11 で本実装に差し替える）:

```swift
// Task 11 でメニューバーアプリの起動処理に差し替える
print("ore-no-mouse-shake")
```

- [ ] **Step 4: 実行して通過を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: PASS（失敗 0 件）

- [ ] **Step 5: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Package.swift Sources/MouseShakeKit/Preferences.swift Sources/OreNoMouseShakeApp/main.swift Tests/MouseShakeKitTests/PreferencesTests.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(app): MouseShakeKit ターゲットと設定の永続化を追加"
```

---

## Task 7: MonotonicClock

CGEvent のタイムスタンプは mach 絶対時間で、**その単位はナノ秒とは限らない**。検証機では timebase が `numer=125, denom=3` であり、素朴に `1e9` で割ると約 41.7 倍ずれる。450ms の時間窓が実質 10.8ms になり検出が成立しなくなるため、変換を明示的に持つ。

**Files:**
- Create: `Sources/MouseShakeKit/MonotonicClock.swift`
- Test: `Tests/MouseShakeKitTests/MonotonicClockTests.swift`

**Interfaces:**
- Consumes: なし
- Produces: `MonotonicClock` (`init()`, `seconds(fromMachTime: UInt64) -> TimeInterval`, `now() -> TimeInterval`)

- [ ] **Step 1: 失敗するテストを書く**

`Tests/MouseShakeKitTests/MonotonicClockTests.swift`:

```swift
import Darwin
import Foundation
import Testing
@testable import MouseShakeKit

@Suite("MonotonicClock")
struct MonotonicClockTests {
    @Test("mach 絶対時間を systemUptime と一致する秒に変換する")
    func matchesSystemUptime() {
        let clock = MonotonicClock()
        let machTime = mach_absolute_time()
        let uptime = ProcessInfo.processInfo.systemUptime

        // どちらも起動からの経過秒数。取得タイミングの差だけずれる。
        #expect(abs(clock.seconds(fromMachTime: machTime) - uptime) < 0.1)
    }

    @Test("生の値を 1e9 で割る素朴な変換とは一致しない場合がある")
    func naiveConversionIsNotAssumed() {
        // timebase が 1:1 の環境ではこの 2 つは一致するので、
        // ここでは「変換結果が systemUptime と整合すること」だけを保証する。
        let clock = MonotonicClock()
        let machTime = mach_absolute_time()
        let converted = clock.seconds(fromMachTime: machTime)
        #expect(converted > 0)
        #expect(abs(converted - ProcessInfo.processInfo.systemUptime) < 0.1)
    }

    @Test("now は単調増加する")
    func nowIsMonotonic() {
        let clock = MonotonicClock()
        let first = clock.now()
        var spin = 0
        while clock.now() == first && spin < 1_000_000 { spin += 1 }
        #expect(clock.now() >= first)
    }

    @Test("経過時間の差が正しくスケールされる")
    func elapsedIntervalIsAccurate() {
        let clock = MonotonicClock()
        let start = clock.now()
        Thread.sleep(forTimeInterval: 0.05)
        let elapsed = clock.now() - start

        // 50ms 寝たので、スケールが正しければ 0.04〜0.20 秒に収まる。
        // 41.7 倍ずれていれば 0.0012 秒程度になり、この範囲を外れる。
        #expect(elapsed > 0.04)
        #expect(elapsed < 0.20)
    }
}
```

- [ ] **Step 2: 実行して失敗を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: FAIL（`cannot find 'MonotonicClock' in scope`）

- [ ] **Step 3: 最小実装**

`Sources/MouseShakeKit/MonotonicClock.swift`:

```swift
import Darwin
import Foundation

/// mach 絶対時間を秒に変換する。
///
/// mach_absolute_time() の単位はナノ秒ではなく、機種依存の tick である。
/// Apple Silicon の検証機では timebase が numer=125 / denom=3 であり、
/// 生の値を 1e9 で割ると約 41.7 倍ずれる。この誤りは
/// 「時間窓が極端に短くなって検出が一切成立しない」という形で現れるため、
/// 変換は必ずこの型を通す。
///
/// 単調増加であり NTP 補正の影響を受けないので、時間窓の判定に使える。
public struct MonotonicClock: Sendable {
    /// mach tick を秒に変換する係数。
    private let secondsPerTick: Double

    public init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        secondsPerTick = Double(info.numer) / Double(info.denom) / 1_000_000_000
    }

    public func seconds(fromMachTime machTime: UInt64) -> TimeInterval {
        Double(machTime) * secondsPerTick
    }

    public func now() -> TimeInterval {
        seconds(fromMachTime: mach_absolute_time())
    }
}
```

- [ ] **Step 4: 実行して通過を確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: PASS（失敗 0 件）

- [ ] **Step 5: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Sources/MouseShakeKit/MonotonicClock.swift Tests/MouseShakeKitTests/MonotonicClockTests.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(app): mach 絶対時間を正しく秒へ変換する時計を追加"
```

---

## Task 8: EventTapController

CGEventTap は自動テストできないため、このタスクの検証は `swift build` と Task 11 完成後の手動確認による。

**Files:**
- Create: `Sources/MouseShakeKit/EventTapController.swift`

**Interfaces:**
- Consumes: `Vector2`, `MonotonicClock`
- Produces: `EventTapController` (`init(onMouseMove:)`, `var isRunning: Bool`, `@discardableResult func start() -> Bool`, `func stop()`), `MouseMove` (`delta: Vector2`, `time: TimeInterval`)

- [ ] **Step 1: 実装を書く**

`Sources/MouseShakeKit/EventTapController.swift`:

```swift
import CoreGraphics
import Foundation
import ShakeDetection

/// マウス移動イベント 1 件。
public struct MouseMove: Sendable {
    public let delta: Vector2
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
        let move = MouseMove(delta: delta, time: clock.seconds(fromMachTime: event.timestamp))

        // ランループソースはメインランループに載せているので、ここは必ずメインスレッド。
        // ただし `MainActor.assumeIsolated { onMouseMove(move) }` と書くと self ごと
        // クロージャに渡ることになり "sending 'self' risks causing data races" で
        // コンパイルが通らない。ハンドラだけをローカルに取り出してから渡す。
        let handler = onMouseMove
        MainActor.assumeIsolated { handler(move) }
    }
}
```

- [ ] **Step 2: ビルドが通ることを確認**

実行: `swift build --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake 2>&1 | tail -5`

期待: `Build complete!`（警告なし）

- [ ] **Step 3: 既存テストが壊れていないことを確認**

実行: `swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake`

期待: PASS（失敗 0 件）

- [ ] **Step 4: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Sources/MouseShakeKit/EventTapController.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(app): マウス移動を購読するイベントタップを追加"
```

---

## Task 9: PermissionGuard

**Files:**
- Create: `Sources/MouseShakeKit/PermissionGuard.swift`

**Interfaces:**
- Consumes: なし
- Produces: `PermissionGuard` (`init(onTrusted:)`, `static func isTrusted(prompt:) -> Bool`, `static func openSystemSettings()`, `func beginPolling()`, `func stopPolling()`)

- [ ] **Step 1: 実装を書く**

`Sources/MouseShakeKit/PermissionGuard.swift`:

```swift
import AppKit
import ApplicationServices
import Foundation

/// アクセシビリティ権限の確認と、付与されるまでの監視を行う。
///
/// 権限がないと CGEventTap を張れず「起動しているのに無反応」になる。
/// silent に放置せず、状態を呼び出し側へ伝えてメニューバーに出す。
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
```

- [ ] **Step 2: ビルドが通ることを確認**

実行: `swift build --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake 2>&1 | tail -5`

期待: `Build complete!`（警告なし。`kAXTrustedCheckOptionPrompt` を直接参照していれば
`reference to var 'kAXTrustedCheckOptionPrompt' is not concurrency-safe` でエラーになる）

- [ ] **Step 3: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Sources/MouseShakeKit/PermissionGuard.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(app): アクセシビリティ権限の確認と監視を追加"
```

---

## Task 10: CursorWarper

**Files:**
- Create: `Sources/MouseShakeKit/CursorWarper.swift`

**Interfaces:**
- Consumes: `WarpTarget`, `DisplayRect`, `Vector2`, `resolveWarpPoint(target:cursor:mainDisplay:displays:)`
- Produces: `CursorWarper` (`static func warp(to: WarpTarget)`, `static func currentCursorPosition() -> Vector2`, `static func mainDisplayRect() -> DisplayRect`, `static func activeDisplayRects() -> [DisplayRect]`)

- [ ] **Step 1: 実装を書く**

`Sources/MouseShakeKit/CursorWarper.swift`:

```swift
import CoreGraphics
import ShakeDetection

/// カーソルを指定のワープ先へ移動させる。
///
/// 座標はすべて左上原点の CG 座標系で扱う。NSScreen（左下原点）は使わない。
public enum CursorWarper {
    public static func warp(to target: WarpTarget) {
        let point = resolveWarpPoint(
            target: target,
            cursor: currentCursorPosition(),
            mainDisplay: mainDisplayRect(),
            displays: activeDisplayRects()
        )

        CGWarpMouseCursorPosition(CGPoint(x: point.x, y: point.y))
        // ワープ直後にマウス入力が一瞬吸われるのを防ぐ。
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// 現在のカーソル位置。CGEvent 由来なので CG 座標系で返る。
    public static func currentCursorPosition() -> Vector2 {
        let location = CGEvent(source: nil)?.location ?? .zero
        return Vector2(x: Double(location.x), y: Double(location.y))
    }

    public static func mainDisplayRect() -> DisplayRect {
        DisplayRect(CGDisplayBounds(CGMainDisplayID()))
    }

    public static func activeDisplayRects() -> [DisplayRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }

        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }

        return ids.prefix(Int(count)).map { DisplayRect(CGDisplayBounds($0)) }
    }
}

extension DisplayRect {
    /// CGRect から変換する。ShakeDetection は CoreGraphics に依存しないので、
    /// 変換はアプリ側のこのアダプタが担う。
    init(_ rect: CGRect) {
        self.init(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.size.width),
            height: Double(rect.size.height)
        )
    }
}
```

- [ ] **Step 2: ビルドが通ることを確認**

実行: `swift build --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake 2>&1 | tail -5`

期待: `Build complete!`

- [ ] **Step 3: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Sources/MouseShakeKit/CursorWarper.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(app): カーソルを中央へワープさせる処理を追加"
```

---

## Task 11: メニューバーと配線（動くアプリ）

ここまでの部品を繋いで実際に動くアプリにする。

**Files:**
- Create: `Sources/MouseShakeKit/MenuBarController.swift`
- Create: `Sources/MouseShakeKit/AppCoordinator.swift`
- Modify: `Sources/OreNoMouseShakeApp/main.swift`

**Interfaces:**
- Consumes: `Preferences`, `ShakeDetector`, `EventTapController`, `PermissionGuard`, `CursorWarper`, `Sensitivity`, `WarpTarget`
- Produces: `MenuBarController` (`init(preferences:delegate:)`, `func refresh(permissionGranted:)`), `MenuBarControllerDelegate`, `AppCoordinator` (`init()`, `func start()`)

- [ ] **Step 1: MenuBarController を書く**

`Sources/MouseShakeKit/MenuBarController.swift`:

```swift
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
            let item = NSMenuItem(title: title(for: target), action: #selector(handleWarpTarget(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = target.rawValue
            item.indentationLevel = 1
            menu.addItem(item)
            warpTargetItems[target] = item
        }
        menu.addItem(.separator())

        menu.addItem(sectionHeader("Sensitivity"))
        for sensitivity in Sensitivity.allCases {
            let item = NSMenuItem(title: title(for: sensitivity), action: #selector(handleSensitivity(_:)), keyEquivalent: "")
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
```

- [ ] **Step 2: AppCoordinator を書く**

`Sources/MouseShakeKit/AppCoordinator.swift`:

```swift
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
        guard detector.feed(delta: move.delta, at: move.time) else { return }
        CursorWarper.warp(to: preferences.warpTarget)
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
        NSApplication.shared.terminate(nil)
    }
}
```

- [ ] **Step 3: main.swift を差し替える**

`Sources/OreNoMouseShakeApp/main.swift`:

```swift
import AppKit
import MouseShakeKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let coordinator = AppCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        coordinator.start()
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
// Dock にもメニューバー（アプリメニュー）にも出さない常駐アプリにする
application.setActivationPolicy(.accessory)
application.run()
```

- [ ] **Step 4: ビルドとテストが通ることを確認**

実行:

```bash
swift build --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake 2>&1 | tail -5
swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake 2>&1 | tail -5
```

期待: 両方とも成功。テストは失敗 0 件。

- [ ] **Step 5: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Sources/MouseShakeKit/MenuBarController.swift Sources/MouseShakeKit/AppCoordinator.swift Sources/OreNoMouseShakeApp/main.swift
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "feat(app): メニューバー常駐と各部品の配線を追加"
```

---

## Task 12: .app バンドル化

**Files:**
- Create: `Resources/Info.plist`
- Create: `scripts/bundle.sh`

**Interfaces:**
- Consumes: `swift build -c release` の成果物
- Produces: `dist/ore-no-mouse-shake.app`

- [ ] **Step 1: Info.plist を書く**

`Resources/Info.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>ore-no-mouse-shake</string>
    <key>CFBundleDisplayName</key>
    <string>ore no mouse shake</string>
    <key>CFBundleIdentifier</key>
    <string>com.trapple.ore-no-mouse-shake</string>
    <key>CFBundleExecutable</key>
    <string>ore-no-mouse-shake</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <!-- Dock にもアプリメニューにも出さないメニューバー常駐アプリ -->
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
```

- [ ] **Step 2: bundle.sh を書く**

`scripts/bundle.sh`:

```bash
#!/usr/bin/env bash
# release ビルドの成果物を .app にまとめて ad-hoc 署名する。
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE_ID="com.trapple.ore-no-mouse-shake"
APP_NAME="ore-no-mouse-shake"
APP_DIR="${REPO_ROOT}/dist/${APP_NAME}.app"

echo "==> release ビルド"
swift build -c release --package-path "${REPO_ROOT}"

BINARY="$(swift build -c release --package-path "${REPO_ROOT}" --show-bin-path)/${APP_NAME}"
if [[ ! -x "${BINARY}" ]]; then
    echo "実行ファイルが見つかりません: ${BINARY}" >&2
    exit 1
fi

echo "==> バンドルを組み立て"
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources"
cp "${BINARY}" "${APP_DIR}/Contents/MacOS/${APP_NAME}"
cp "${REPO_ROOT}/Resources/Info.plist" "${APP_DIR}/Contents/Info.plist"

echo "==> ad-hoc 署名"
# bundle identifier を固定しておくことで、再ビルド時の権限剥落を可能な範囲で抑える
codesign --force --sign - --identifier "${BUNDLE_ID}" "${APP_DIR}"
codesign --verify --verbose "${APP_DIR}"

echo "==> 完成: ${APP_DIR}"
```

- [ ] **Step 3: 実行して .app が生成されることを確認**

実行:

```bash
chmod +x /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake/scripts/bundle.sh
/Users/trapple/repos/github.com/trapple/ore-no-mouse-shake/scripts/bundle.sh
```

期待: `==> 完成: .../dist/ore-no-mouse-shake.app` と表示され、`codesign --verify` が
`valid on disk` / `satisfies its Designated Requirement` を出す。

- [ ] **Step 4: 構造を検証**

実行:

```bash
ls -R /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake/dist/ore-no-mouse-shake.app
/usr/libexec/PlistBuddy -c "Print :LSUIElement" /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake/dist/ore-no-mouse-shake.app/Contents/Info.plist
```

期待: `Contents/MacOS/ore-no-mouse-shake` と `Contents/Info.plist` が存在し、`LSUIElement` が `true`。

- [ ] **Step 5: 手動での動作確認**

実行: `open /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake/dist/ore-no-mouse-shake.app`

確認する項目:

1. Dock にアイコンが出ないこと
2. メニューバーに警告アイコンが出て、「アクセシビリティ権限を許可…」が表示されること
3. 権限を付与すると、**アプリを再起動せずに**アイコンが通常表示へ変わり、権限メニュー項目が消えること
4. マウスを左右に素早く振るとカーソルがメインディスプレイ中央へ飛ぶこと
5. 斜め（45度）・上下（90度）に振っても同様に飛ぶこと
6. 「Warp to → Current display center」に切り替えると、カーソルのいる画面の中央へ飛ぶこと（複数ディスプレイ環境のみ）
7. Sensitivity を Low / High に切り替えると発火しやすさが変わること
8. 通常のポインティング操作や、円を描く動きで誤爆しないこと
9. Enabled をオフにすると振っても反応しなくなること
10. Quit で終了すること

期待どおりに動かない場合、感度パラメータ（`Sources/ShakeDetection/Sensitivity.swift`）を
実機の感触に合わせて調整し、Task 2 のテストの期待値も合わせて更新する。

- [ ] **Step 6: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add Resources/Info.plist scripts/bundle.sh
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "build: .app バンドル化と ad-hoc 署名のスクリプトを追加"
```

---

## Task 13: README と CI

**Files:**
- Create: `README.md`
- Create: `.github/workflows/ci.yml`

**Interfaces:**
- Consumes: `scripts/bundle.sh`
- Produces: なし

- [ ] **Step 1: README を書く**

`README.md`:

````markdown
# ore-no-mouse-shake

マウスを素早く振るとカーソルをディスプレイ中央にワープさせる macOS メニューバー常駐ツール。

macOS には「マウスポインタを振ると一時的にカーソルが拡大する」機能があるが、これは
カーソルの位置を知らせるだけで位置そのものは動かさない。本ツールは同じ「振る」操作に対して
**カーソルを決まった場所へ戻す**挙動を足す。

水平・垂直・斜めのどの方向に振っても発火する。

## 仕組み

macOS のシェイク拡大機能には発火を外部へ通知する API がないため、本ツールは OS の機能を
拡張するのではなく、CGEventTap でマウス移動を監視して**シェイク検出を自前で実装し並走させる**。
OS 側の拡大は独立して発火するので、結果として「拡大する＋中央に来る」が同時に起きる。

判定は進行方向の折り返し角による。ストロークの累積方向に対して一定角度以上戻ったら「反転」と
数え、時間窓内に規定回数の反転が溜まれば成立する。軸を固定しないので任意の方向に対応する。

## 必要環境

- macOS 13 以降
- Swift 6.0 以降のツールチェイン（ビルド時のみ）

## ビルドとインストール

```bash
git clone https://github.com/trapple/ore-no-mouse-shake.git
cd ore-no-mouse-shake
./scripts/bundle.sh
open dist/ore-no-mouse-shake.app
```

初回起動時にアクセシビリティ権限を求められる。付与すると再起動なしで有効になる。

権限を後から与える場合は、メニューバーアイコンから「アクセシビリティ権限を許可…」を選ぶと
システム設定の該当画面が開く。

### ログイン時に自動起動する

システム設定 → 一般 → ログイン項目 に `dist/ore-no-mouse-shake.app` を追加する。

## 設定

メニューバーアイコンから変更する。設定は自動で保存される。

| 項目 | 内容 |
|---|---|
| Enabled | 有効 / 無効。無効にするとイベント監視自体を止める |
| Warp to | ワープ先。メインディスプレイ中央 / カーソルのいるディスプレイ中央 |
| Sensitivity | 検出感度。Low / Medium / High |

### 感度プリセット

| | 反転回数 | 時間窓 | 最小ストローク | 折り返し角の下限 | クールダウン |
|---|---|---|---|---|---|
| Low | 5 | 400ms | 60px | 150° | 1.0s |
| Medium（既定） | 4 | 450ms | 40px | 135° | 1.0s |
| High | 3 | 500ms | 25px | 120° | 1.0s |

## 既知の制限

- **OS 標準のシェイク拡大と完全には一致しない。** OS 側の判定ロジックは非公開なので、
  拡大せずにワープだけ起きる、あるいはその逆が起こりうる。
- **再ビルドで権限が外れることがある。** ad-hoc 署名はビルドごとに署名が変わるため、
  アクセシビリティ権限の再付与が必要になる場合がある。
- **相対マウス入力を使うアプリ（一部のゲーム等）では意図しない挙動になりうる。**
  メニューから Enabled をオフにして回避する。

## 開発

```bash
swift build     # ビルド
swift test      # テスト
```

検出ロジックは `Sources/ShakeDetection/` に副作用なしで隔離してあり、テストから任意方向の
振りを合成して検証できる。感度を調整する場合は `Sources/ShakeDetection/Sensitivity.swift`
のプリセット値を変更し、`Tests/ShakeDetectionTests/SensitivityTests.swift` の期待値も
合わせて更新する。

## ライセンス

MIT
````

- [ ] **Step 2: CI ワークフローを書く**

`.github/workflows/ci.yml`:

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:

jobs:
  test:
    runs-on: macos-15
    steps:
      - uses: actions/checkout@v4

      - name: Swift のバージョンを表示
        run: swift --version

      - name: ビルド
        run: swift build

      - name: テスト
        run: swift test

      - name: .app バンドル化が通ることを確認
        run: ./scripts/bundle.sh
```

- [ ] **Step 3: ローカルで CI と同じ手順が通ることを確認**

実行:

```bash
swift build --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake
swift test --package-path /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake
/Users/trapple/repos/github.com/trapple/ore-no-mouse-shake/scripts/bundle.sh
```

期待: 3 つとも成功する。

- [ ] **Step 4: commit**

```bash
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake add README.md .github/workflows/ci.yml
git -C /Users/trapple/repos/github.com/trapple/ore-no-mouse-shake commit -m "docs: README と CI ワークフローを追加"
```

---

## 完了条件

- `swift test` が全件 PASS する
- `./scripts/bundle.sh` が `dist/ore-no-mouse-shake.app` を生成し `codesign --verify` を通る
- Task 12 Step 5 の手動確認 10 項目がすべて期待どおり
- spec の成功基準 5 項目を満たす
