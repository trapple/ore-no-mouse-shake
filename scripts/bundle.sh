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
