#!/usr/bin/env bash
# 署名済みの .app を Apple の公証（notarization）に出し、チケットを添付する。
#
# 事前に一度だけ認証情報をキーチェーンに保存しておくこと:
#
#   xcrun notarytool store-credentials ore-no-mouse-shake \
#       --apple-id <Apple ID> --team-id <Team ID>
#
# App 固有パスワードは https://account.apple.com/ の
# 「サインインとセキュリティ」→「App用パスワード」で発行する。
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="ore-no-mouse-shake"
APP_DIR="${REPO_ROOT}/dist/${APP_NAME}.app"
ZIP_PATH="${REPO_ROOT}/dist/${APP_NAME}.zip"
PROFILE="${ORE_NO_MOUSE_SHAKE_NOTARY_PROFILE:-ore-no-mouse-shake}"
# 応答を無限に待たないよう上限を設ける
SUBMIT_TIMEOUT="${ORE_NO_MOUSE_SHAKE_NOTARY_TIMEOUT:-30m}"

if [[ ! -d "${APP_DIR}" ]]; then
    echo "アプリが見つかりません: ${APP_DIR}" >&2
    echo "先に ./scripts/bundle.sh を実行してください。" >&2
    exit 1
fi

echo "==> 署名を確認"
# grep -q はマッチした時点で終了するため、pipefail 下では上流が SIGPIPE で落ちて
# パイプライン全体が非ゼロ終了になる。パイプを使わず bash のパターン一致で判定する。
SIGN_INFO="$(codesign -dvv "${APP_DIR}" 2>&1 || true)"
if [[ "${SIGN_INFO}" != *"Authority=Developer ID Application"* ]]; then
    echo "Developer ID Application で署名されていません。" >&2
    echo "ad-hoc 署名のままでは公証に出せません。証明書のある環境で" >&2
    echo "./scripts/bundle.sh を実行し直してください。" >&2
    exit 1
fi
grep -E 'Authority=Developer ID Application|TeamIdentifier' <<<"${SIGN_INFO}" || true

echo "==> zip を作成"
# 公証には ditto でのアーカイブが要る（拡張属性と署名を保つため）
rm -f "${ZIP_PATH}"
ditto -c -k --keepParent "${APP_DIR}" "${ZIP_PATH}"

echo "==> 公証に提出（完了まで待つ。数分かかることがある）"
xcrun notarytool submit "${ZIP_PATH}" \
    --keychain-profile "${PROFILE}" \
    --timeout "${SUBMIT_TIMEOUT}" \
    --wait

echo "==> チケットを添付"
# staple しておくとオフラインでも Gatekeeper が検証できる
xcrun stapler staple "${APP_DIR}"

echo "==> 検証"
xcrun stapler validate "${APP_DIR}"
spctl --assess --type execute --verbose=4 "${APP_DIR}"

rm -f "${ZIP_PATH}"
echo "==> 完了: ${APP_DIR}"
