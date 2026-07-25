#!/usr/bin/env bash
# 署名済みの .app を Apple の公証（notarization）に出し、チケットを添付する。
# 事前準備と手順は README「公証（notarization）」を参照。
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

ZIP_PATH="${REPO_ROOT}/dist/${APP_NAME}.zip"
PROFILE="${ORE_NO_MOUSE_SHAKE_NOTARY_PROFILE:-${APP_NAME}}"

if [[ ! -d "${APP_DIR}" ]]; then
    echo "アプリが見つかりません: ${APP_DIR}" >&2
    echo "先に ./scripts/bundle.sh を実行してください。" >&2
    exit 1
fi

echo "==> 署名を確認"
# grep -q はマッチした時点で終了するため、pipefail 下では上流が SIGPIPE で落ちて
# パイプライン全体が非ゼロ終了になる。パイプを使わず bash のパターン一致で判定する。
SIGN_INFO="$(codesign -dvv "${APP_DIR}" 2>&1 || true)"
if [[ "${SIGN_INFO}" != *"Authority=${DEVELOPER_ID_PREFIX}"* ]]; then
    echo "${DEVELOPER_ID_PREFIX} で署名されていません。" >&2
    echo "ad-hoc 署名のままでは公証に出せません。証明書のある環境で" >&2
    echo "./scripts/bundle.sh を実行し直してください。" >&2
    exit 1
fi
grep -E 'Authority=|TeamIdentifier' <<<"${SIGN_INFO}" || true

echo "==> zip を作成"
# 失敗して途中で抜けても中間生成物を残さない
trap 'rm -f "${ZIP_PATH}"' EXIT
# 公証には ditto でのアーカイブが要る（拡張属性と署名を保つため）
ditto -c -k --keepParent "${APP_DIR}" "${ZIP_PATH}"

echo "==> 公証に提出（完了まで待つ。数分かかることがある）"
# 応答を無限に待たないよう上限を設ける
xcrun notarytool submit "${ZIP_PATH}" \
    --keychain-profile "${PROFILE}" \
    --timeout 30m \
    --wait

echo "==> チケットを添付"
# staple しておくとオフラインでも Gatekeeper が検証できる。
# 添付に失敗すれば非ゼロ終了するので、別途 stapler validate はしない。
xcrun stapler staple "${APP_DIR}"

echo "==> 検証"
spctl --assess --type execute --verbose=4 "${APP_DIR}"

echo "==> 完了: ${APP_DIR}"
