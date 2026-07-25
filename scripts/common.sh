#!/usr/bin/env bash
# bundle.sh / notarize.sh が共有する定義。単体では実行しない。
#
# dist/ の配置と署名 ID の解決をここに集約する。両スクリプトが個別に持つと、
# アプリ名や出力先を変えたときに一方だけが追従せず、
# 「アプリが見つかりません」という原因の分かりにくい失敗になる。

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="ore-no-mouse-shake"
APP_DIR="${REPO_ROOT}/dist/${APP_NAME}.app"

# 正式署名に使う証明書の種別。bundle.sh の選択と notarize.sh の検査で
# 同じ文字列を見るようにして、両者の判断が食い違わないようにする。
DEVELOPER_ID_PREFIX="Developer ID Application"

# キーチェーンから Developer ID Application 証明書の名前を列挙する（1 行 1 件）。
# 見つからなければ何も出力しない。
find_developer_id_identities() {
    security find-identity -v -p codesigning 2>/dev/null \
        | awk -F'"' -v prefix="${DEVELOPER_ID_PREFIX}" \
            'index($2, prefix) == 1 { print $2 }'
}
