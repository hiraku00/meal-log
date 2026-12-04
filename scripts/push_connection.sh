#!/bin/bash
# Mac のキーチェーンにある接続情報を端末へ送る。アプリは次に前に来たとき Keychain に入れて、ファイルを消す。
# secret は画面・ログ・コマンドの引数に出さない。

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"

# サービス名が同じ項目のうち、アカウント名（= client id）が .access で終わるもの
CLIENT_ID=$(security dump-keychain 2>/dev/null | grep -B12 -A2 "\"svce\"<blob>=\"$KEYCHAIN_SERVICE\"" |
  grep '"acct"' | grep '\.access"' | head -n 1 | sed -E 's/.*="(.*)"$/\1/' || true)
if [[ -z "$CLIENT_ID" ]]; then
  echo "キーチェーンに $KEYCHAIN_SERVICE がありません（README を参照）。" >&2
  exit 1
fi
CLIENT_SECRET=$(security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$CLIENT_ID" -w)

TMP=$(mktemp -t meallog_connection)
trap 'rm -f "$TMP"' EXIT
BASE_URL="$BASE_URL" CLIENT_ID="$CLIENT_ID" CLIENT_SECRET="$CLIENT_SECRET" \
  jq -n '{baseURL: env.BASE_URL, clientId: env.CLIENT_ID, clientSecret: env.CLIENT_SECRET}' > "$TMP"

if ! xcrun devicectl device copy to --device "$DEVICE_ID" --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" \
  --source "$TMP" --destination Documents/meallog_connection.json >/dev/null 2>&1; then
  echo "接続情報を送れませんでした（端末がつながっているか確認してください）。" >&2
  exit 1
fi
echo "接続情報を送りました。アプリを開くと取り込まれます。"
