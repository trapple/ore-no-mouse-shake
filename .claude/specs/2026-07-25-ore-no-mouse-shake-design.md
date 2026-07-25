# ore-no-mouse-shake 設計

## 目的

macOS には「マウスポインタを振ると一時的にカーソルが拡大する」機能がある。これは
カーソルの現在位置を知らせるだけで、位置そのものは動かさない。

本ツールは同じ「振る」という操作に対して、**カーソルをディスプレイ中央へワープさせる**
挙動を追加する。「カーソルを見失ったら振る → 決まった場所に戻ってくる」という一手を作る
のがゴール。

## 前提と制約

macOS の「マウスポインタを振って探す」機能には、発火を外部へ通知する公開 API も
フックポイントも存在しない。カーソル拡大は WindowServer 内部で完結しており、割り込め
ない。

したがって本ツールは OS の機能を拡張するのではなく、**シェイク検出を自前で実装して
並走させる**。OS 側の拡大は独立して発火するため、結果として「拡大する＋中央に来る」が
同時に起きる。

この構造から来る受け入れ上の制約:

- OS の判定ロジックは非公開なので、自前判定と OS の拡大が完全一致することはない。
  拡大せずにワープだけ起きる／その逆が起こりうる。これは仕様として許容する。
- 相対マウス入力を使うアプリ（一部のゲーム等）では意図しない挙動になりうる。
  v1 では対策せず、メニューから Enabled をオフにして回避する。

## 成功基準

1. 水平・垂直・斜め（45度/135度）のいずれの方向に振っても発火する
2. 通常のマウス操作（ポインティング、ドラッグ、円を描く動き）で誤爆しない
3. ワープ先をメインディスプレイ中央／カーソルのいるディスプレイ中央から選べる
4. 感度を 3 段階から選べ、選択がアプリ再起動後も保持される
5. 権限未付与や内部エラーで無反応になったとき、その状態がメニューバー上で分かる

## 配布形態

メニューバー常駐 `.app`（`LSUIElement=true`、Dock に出さない）。

CLI バイナリではなく `.app` にする理由は権限にある。CGEventTap にはアクセシビリティ権限
が必要で、この権限はコード署名／バンドル単位で付与される。ターミナルから素の CLI を起動
すると権限は親のターミナルアプリに紐づき、「ターミナルに権限を与えれば何でも動く」状態に
なるうえ、ビルドし直すたびに挙動が不安定になる。

## パッケージ構成

```
ore-no-mouse-shake/
├── Package.swift
├── Sources/
│   ├── ShakeDetection/          # ライブラリ。AppKit/CoreGraphics 非依存、副作用なし
│   │   ├── ShakeDetector.swift
│   │   └── Sensitivity.swift
│   └── OreNoMouseShake/         # 実行ターゲット。副作用を持つ層
│       ├── main.swift
│       ├── AppDelegate.swift
│       ├── EventTapController.swift
│       ├── CursorWarper.swift
│       ├── MenuBarController.swift
│       ├── Preferences.swift
│       └── PermissionGuard.swift
├── Tests/ShakeDetectionTests/
├── Resources/Info.plist
└── scripts/bundle.sh            # .app バンドル化 + ad-hoc 署名
```

検出ロジックを純粋ライブラリとして切り離すのが構成上の要点。CGEventTap も
CGWarpMouseCursorPosition も自動テストが事実上不可能なので、テストしたい部分
（＝チューニングで一番いじる部分）だけを副作用ゼロの層に隔離する。

## コンポーネント

| コンポーネント | 責務 | 依存 |
|---|---|---|
| `ShakeDetector` | `(移動ベクトル, 時刻)` の列を食って「シェイク成立」を返す状態機械。時計を持たず時刻は引数で受ける | なし |
| `Sensitivity` | Low/Medium/High → 検出パラメータへの写像 | なし |
| `EventTapController` | CGEventTap の生成・破棄・タイムアウト無効化からの自動復帰 | CoreGraphics |
| `CursorWarper` | ワープ先座標の算出とカーソル移動 | CoreGraphics |
| `Preferences` | UserDefaults ラッパ（enabled / warpTarget / sensitivity） | Foundation |
| `MenuBarController` | NSStatusItem + NSMenu、状態のチェックマーク反映 | AppKit |
| `PermissionGuard` | アクセシビリティ権限の確認・監視と設定アプリへの誘導 | ApplicationServices |

`ShakeDetector` が時計を持たないのは、テストで「350ms 後に反転」といった時系列を即座に
合成するため。ここを `Date()` 直読みにすると検出ロジックのテストが実時間待ちになって
成立しない。

注入する時刻は**単調増加の経過秒数**（`TimeInterval`）とする。壁時計時刻ではないので
タイムゾーンも時刻補正も関係しない。実行側は CGEvent のタイムスタンプ（Mach 絶対時間）を
秒に変換して渡す。壁時計を使うと NTP 補正で時間窓の判定が壊れうるため、単調時計に限定する。

## 検出アルゴリズム（方向転換角ベース）

軸を固定せず、**進行方向がどれだけ折り返したか**で判定する。

1. イベントから移動ベクトル `v = (deltaX, deltaY)` を取る（両成分を使う）
2. **ストローク** = 進行方向がおおむね一定な連続区間。ストローク方向 `D` はその区間の
   累積ベクトル
3. 新しい `v` の単位ベクトルと `D̂` の内積が `cos(θ_min)` を下回ったら「折り返した」と判定
4. そのとき直前ストロークの累積距離 `|D|`（向きによらないノルム）が
   `minStrokeDistance` 以上なら**反転 1 回**として時刻をリングバッファに記録。
   未満なら手ブレとして捨てる
5. リングバッファ内の反転が `timeWindow` 内に `requiredReversals` 回以上あればシェイク成立
6. 成立後は `cooldown` の間は判定を止め、バッファをクリアする

軸を推定せず「累積方向に対してどれだけ戻ったか」だけを見るので、水平振り・斜め振り・
垂直振りが同一のコードパスで等しく発火する。振っている最中に向きが変わっても、各反転が
独立に判定されるので追従する。

### 設計上の 2 つの棄却条件

**最小ストローク距離**（手順 4）は手ブレ対策。単純に折り返しだけ数えると、ゆっくりした
通常操作でも微細な揺れで反転が積み上がって暴発する。

**折り返し角の下限**（手順 3）は円運動対策。内積を単に「負なら反転」（＝90度超）にすると、
円を描く動きが反転の連続として誤検出される。下限を 90 度より厳しく取ることで、円運動では
半周してようやく 1 反転しか立たなくなり、「時間窓内に 3〜5 回」の条件で弾ける。

### 感度プリセット

| | 反転回数 | 時間窓 | 最小ストローク | 折り返し角の下限 | クールダウン |
|---|---|---|---|---|---|
| Low（鈍い） | 5 | 400ms | 60px | 150° | 1.0s |
| Medium（既定） | 4 | 450ms | 40px | 135° | 1.0s |
| High（敏感） | 3 | 500ms | 25px | 120° | 1.0s |

これらは実機で振って調整する前提の初期値。OS 標準のシェイク拡大と完全一致はしない
（判定ロジックが非公開のため）。

## イベントタップ

タップは **listenOnly** で張る。イベントを改変しないので、万一タップ処理が詰まっても
ユーザーのマウス操作自体は壊れない。

購読対象は `mouseMoved` と 3 種の `*MouseDragged`（left/right/other）。ドラッグ中に
振っても効くようにする。

**無効化からの復帰が必須**。処理が重いと macOS がタップを `kCGEventTapDisabledByTimeout`
で切り離し、放置すると二度と反応しなくなる。このイベントを受け取ったら `CGEvent.tapEnable`
で張り直す。ここを書き忘れると「たまに効かなくなる常駐アプリ」になる。

`tapCreate` が nil を返した場合は権限なしとみなして `PermissionGuard` に制御を戻す。

Enabled をオフにしたときは**タップ自体を破棄する**（張ったままイベントを捨てるのではなく）。
オフの間は一切のイベント処理が走らないことを保証し、CPU も使わない。再度オンにしたら
張り直す。

## 座標系

CGEventTap・`CGDisplayBounds`・`CGWarpMouseCursorPosition` はすべて**左上原点の CG 座標系**。
`NSScreen` だけが左下原点なので、**NSScreen は一切使わない**。座標系を 1 つに統一して
変換バグの余地を消す。

- Main display center: `CGDisplayBounds(CGMainDisplayID())` の中心
- Current display center: 現在のカーソル位置を `CGGetDisplaysWithPoint` に渡して
  ディスプレイを特定し、その bounds の中心。該当ディスプレイなしならメインへフォールバック

ワープは `CGWarpMouseCursorPosition` の直後に `CGAssociateMouseAndMouseCursorPosition(1)`
を呼ぶ。これがないとワープ直後に一瞬マウス入力が吸われる。

## 権限とエラーハンドリング

`AXIsProcessTrustedWithOptions` で起動時に権限を確認する。方針は Fail Fast。
**黙って動かない状態を作らない**。この手のツールで一番多い体験の壊れ方が「起動はして
いるが権限がなくて無反応」なので、状態をメニューバーアイコンに出す。

| 状態 | アイコン | メニュー |
|---|---|---|
| 正常稼働 | 通常 | Enabled ✓ |
| Enabled オフ | 淡色 | Enabled 未チェック |
| 権限なし | 警告付き | 先頭に「アクセシビリティ権限を許可…」 |

権限項目を選ぶとシステム設定のプライバシー画面
（`x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`）を開く。

付与を検知するため 1 秒間隔でポーリングし、trusted になった瞬間に自動でタップを張る。
macOS は権限付与後にアプリ再起動を要求することがあるため、再起動不要にするための処理。

エラーはすべてメニューバー上で可視化し、silent skip しない。

## メニュー構成

```
🖱  (メニューバー)
 ✓ Enabled
 ────────────────
 Warp to
   ✓ Main display center
     Current display center
 ────────────────
 Sensitivity
     Low
   ✓ Medium
     High
 ────────────────
 Quit
```

設定は UserDefaults に永続化する（`enabled` / `warpTarget` / `sensitivity`）。

## ビルドと配布

`swift build -c release` の成果物を `scripts/bundle.sh` が `.app` に組み立てる。

- `Contents/MacOS/ore-no-mouse-shake`
- `Contents/Info.plist`: `LSUIElement=true`、`CFBundleIdentifier=com.trapple.ore-no-mouse-shake`
- `codesign --force --sign - --identifier com.trapple.ore-no-mouse-shake` で ad-hoc 署名

**運用上の注意**: ad-hoc 署名はビルドごとに署名が変わるため、再ビルドするとアクセシビリティ
権限が外れて再許可が必要になることがある。bundle identifier を固定して影響を抑えるが、
完全には避けられない。README に明記する。

## テスト方針

`ShakeDetection` は AppKit 非依存なので CI（GitHub Actions の macOS runner）でそのまま回る。

- **方向不変性**: 0°/45°/90°/135° の振りが同一パラメータで等しく成立する
- **手ブレ棄却**: 最小ストローク未満の微細往復をいくら流しても成立しない
- **円運動の棄却**: 円軌道サンプルで成立しない
- **時間窓**: 反転が窓外に散れば不成立
- **クールダウン**: 成立直後の連続振りで 2 回目が発火しない

イベントタップとワープの実機確認は手動。手順を README に置く。

## v1 スコープ外

- **ログイン時の自動起動**: `.app` をログイン項目に追加すれば OS 標準機能で済む。
  README に手順を書く
- **設定ウィンドウ**: 感度は 3 段プリセットのみ。数値の直接編集は行わない
- **相対マウス入力アプリの自動除外**: メニューの Enabled オフで回避する
- **グローバルショートカット**: 振る操作のみをトリガとする
