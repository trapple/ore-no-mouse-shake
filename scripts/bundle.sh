#!/usr/bin/env bash
# release ビルドの成果物を .app にまとめて署名する。
# 署名 ID の決め方と ad-hoc の注意点は README「署名について」を参照。
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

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
    IDENTITIES="$(find_developer_id_identities)"
    IDENTITY_COUNT="$(grep -c . <<<"${IDENTITIES}" || true)"

    # 証明書更新の直後は新旧 2 枚が有効な状態になる。黙って先頭を選ぶと
    # 意図しない証明書で署名され、公証の提出時まで気づけない。
    if [[ "${IDENTITY_COUNT}" -gt 1 ]]; then
        echo "Developer ID 証明書が複数見つかりました:" >&2
        sed 's/^/    /' <<<"${IDENTITIES}" >&2
        echo "ORE_NO_MOUSE_SHAKE_SIGN_IDENTITY で使うものを指定してください。" >&2
        exit 1
    fi
    SIGN_IDENTITY="${IDENTITIES}"
fi

# "-" は codesign における ad-hoc 指定。証明書が見つからない場合も同じ扱いにする。
CODESIGN_OPTS=()
if [[ -z "${SIGN_IDENTITY}" || "${SIGN_IDENTITY}" == "-" ]]; then
    SIGN_IDENTITY="-"
    echo "    ad-hoc 署名（リビルドのたびにアクセシビリティ権限が外れます）"
else
    echo "    ${SIGN_IDENTITY}"
    # Hardened Runtime とセキュアタイムスタンプは公証の前提条件。
    # Hardened Runtime が制限するのはコード注入や未署名ライブラリのロードであって、
    # 自プロセスにロード済みのシンボルを dlsym で引くことは妨げない。
    CODESIGN_OPTS=(--options runtime --timestamp)
fi

echo "==> 署名"
# 署名時の identifier は指定しない。指定すると Info.plist の CFBundleIdentifier と
# 二重管理になり、片方だけ変えたときに TCC が別アプリと見なして権限が外れる。
codesign --force --sign "${SIGN_IDENTITY}" \
    ${CODESIGN_OPTS[@]+"${CODESIGN_OPTS[@]}"} \
    "${APP_DIR}"

echo "==> 署名を検証"
codesign --verify --strict --verbose=2 "${APP_DIR}"

echo "==> 完成: ${APP_DIR}"
