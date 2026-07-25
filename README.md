# ore-no-mouse-shake

マウスを素早く振るとカーソルをディスプレイ中央にワープさせる macOS メニューバー常駐ツール。

macOS には「マウスポインタを振ると一時的にカーソルが拡大する」機能があるが、これは
カーソルの位置を知らせるだけで位置そのものは動かさない。本ツールは同じ「振る」操作に対して
**カーソルを決まった場所へ戻す**挙動を足す。

水平・垂直・斜めのどの方向に振っても発火する。

## 仕組み

macOS のシェイク拡大機能には発火を外部へ通知する API がないため、本ツールは OS の機能を
拡張するのではなく、CGEventTap でマウス移動を監視して**シェイク検出を自前で実装し並走させる**。

判定は進行方向の折り返し角による。ストロークの累積方向に対して一定角度以上戻ったら「反転」と
数え、時間窓内に規定回数の反転が溜まれば成立する。軸を固定しないので任意の方向に対応する。

### 拡大表示も自前で描く

当初は「OS の拡大はそのまま起き、それに加えてカーソルが中央に来る」という想定だったが、
実機で検証したところ**両立しなかった**。カーソルのワープが不連続なジャンプとして OS 内部の
シェイク検出をリセットしてしまい、OS 側は毎回あと一歩で振り出しに戻される。感度を最も鈍い
Low にしても本ツールの判定が先に成立した。

そのため拡大表示も自前で描いている。ワープ完了後、移動先に透明なオーバーレイを出して
現在のカーソル画像を 3.5 倍で表示し、約 1 秒かけて消す。表示中は実カーソルを隠すので、
画面に出るポインタは拡大像ひとつだけになる。表示中はカーソルに追従する。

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

### 署名について

`scripts/bundle.sh` は署名 ID を自動で選ぶ。

1. 環境変数 `ORE_NO_MOUSE_SHAKE_SIGN_IDENTITY` が設定されていればそれを使う
   （`-` を指定すると ad-hoc 署名を強制できる）
2. なければキーチェーンの **Developer ID Application** 証明書を探して使う。
   証明書更新の直後などで複数見つかった場合は、黙って選ばずエラーで止まる。
   環境変数で使うものを指定する
3. それもなければ **ad-hoc 署名**（`codesign --sign -`）にフォールバックする

証明書を持たない環境（CI など）でもビルドが通るようにするためのフォールバックであって、
ad-hoc は常用向けではない。ad-hoc だとビルドのたびに署名が変わり、アクセシビリティ権限が
毎回外れる。

Developer ID で署名する場合は Hardened Runtime（`--options runtime`）と
セキュアタイムスタンプ（`--timestamp`）も付く。どちらも公証（notarization）の前提条件。

### 公証（notarization）

他の Mac に配布する場合は公証が要る。自分の Mac でビルドして使うだけなら不要
（ローカルビルドには quarantine 属性が付かないため、公証なしでも起動できる）。

初回だけ認証情報をキーチェーンに保存する。App 固有パスワードは
https://account.apple.com/ の「サインインとセキュリティ」→「App用パスワード」で発行する。
Team ID は `security find-identity -v -p codesigning` の出力で証明書名の括弧内に出る。

```bash
xcrun notarytool store-credentials ore-no-mouse-shake \
    --apple-id <Apple ID> --team-id <Team ID>
```

プロファイル名の既定値はアプリ名と同じ `ore-no-mouse-shake`。

以後は署名済みの `.app` に対してスクリプトを実行するだけ。

```bash
./scripts/bundle.sh      # Developer ID で署名
./scripts/notarize.sh    # 公証 + stapling + 検証
```

`notarize.sh` は ad-hoc 署名の `.app` を弾き、提出・チケットの添付（staple）・
Gatekeeper 判定までを一度に行う。staple しておくとオフラインでも検証が通る。

プロファイル名を変えたい場合は `ORE_NO_MOUSE_SHAKE_NOTARY_PROFILE` で指定する。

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

- **OS 標準のシェイク拡大は発火しなくなる。** 本ツールのワープが OS 内部の検出状態を
  リセットするため。代わりに自前の拡大表示を出している（上記参照）。
- **拡大表示中はポインタがわずかに遅れる。** 拡大像の移動は CGEventTap 経由なので、
  OS が直接描く実カーソルより 20〜40ms 遅れる。実カーソルを隠している 1 秒間は
  この遅れが直接見える。
- **実カーソルを隠すのに非公開 API を使っている。** `CGDisplayHideCursor` は
  フォアグラウンドのアプリからしか効かないため、`CGSSetConnectionProperty` で
  `SetsCursorInBackground` フラグを立てている。macOS の更新で壊れる可能性がある。
  壊れた場合は「実カーソルが隠れず拡大像と二重に見える」という形で劣化し、
  ワープ自体は動き続ける（dlsym で動的に解決しているため起動不能にはならない）。
- **ad-hoc 署名でビルドすると、再ビルドのたびに権限が外れる。** ad-hoc 署名は
  ビルドごとに署名が変わるため、macOS が別アプリと見なす。Developer ID 証明書があれば
  自動的にそちらで署名されるのでこの問題は起きない（「署名について」参照）。
  権限が外れた場合は
  `tccutil reset Accessibility com.trapple.ore-no-mouse-shake` でリセットしてから
  入れ直すと確実。
- **診断ログ。** 検出とワープの記録が `~/Library/Logs/ore-no-mouse-shake.log` に残る。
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
