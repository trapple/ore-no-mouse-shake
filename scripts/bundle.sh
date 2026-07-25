#!/usr/bin/env bash
# release ビルドの成果物を .app にまとめて署名する。
#
# 署名 ID は次の順で決める:
#   1. 環境変数 ORE_NO_MOUSE_SHAKE_SIGN_IDENTITY
#   2. キーチェーンの Developer ID Application 証明書
#   3. ad-hoc 署名（証明書を持たない環境向けのフォールバック）
#
# ad-hoc はビルドごとに署名が変わるため、macOS が別アプリと見なして
# アクセシビリティ権限が毎回外れる。常用するなら証明書で署名すること。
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

echo "==> 署名 ID を決定"
SIGN_IDENTITY="${ORE_NO_MOUSE_SHAKE_SIGN_IDENTITY:-}"
if [[ -z "${SIGN_IDENTITY}" ]]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
        | grep 'Developer ID Application' \
        | head -1 \
        | sed -E 's/.*"(.*)"$/\1/')" || true
fi

# "-" は codesign における ad-hoc 指定なので、明示された場合もフォールバック扱いにする
if [[ -n "${SIGN_IDENTITY}" && "${SIGN_IDENTITY}" != "-" ]]; then
    echo "    Developer ID: ${SIGN_IDENTITY}"
    # Hardened Runtime とセキュアタイムスタンプは公証の前提条件。
    # Hardened Runtime が制限するのはコード注入や未署名ライブラリのロードであって、
    # 自プロセスにロード済みのシンボルを dlsym で引くことは妨げない。
    codesign --force \
        --sign "${SIGN_IDENTITY}" \
        --identifier "${BUNDLE_ID}" \
        --options runtime \
        --timestamp \
        "${APP_DIR}"
else
    echo "    証明書が見つからないため ad-hoc 署名にフォールバックします"
    echo "    （リビルドのたびにアクセシビリティ権限が外れます）"
    codesign --force --sign - --identifier "${BUNDLE_ID}" "${APP_DIR}"
fi

echo "==> 署名を検証"
codesign --verify --strict --verbose=2 "${APP_DIR}"

echo "==> 完成: ${APP_DIR}"
