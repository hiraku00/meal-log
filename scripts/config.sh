#!/bin/bash
# 再ビルドと接続情報の送り込みの共通設定。このマシンだけの値は config.local.sh（Git 管理外）に置く。

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE_ID="com.hiraku.MealLog"
LOG_DIR="$HOME/Library/Logs/MealLogRebuild"
LOG_RETENTION_DAYS=14
KEYCHAIN_SERVICE="meal-log:ios-token"

LOCAL_CONFIG="$PROJECT_DIR/scripts/config.local.sh"
if [[ ! -f "$LOCAL_CONFIG" ]]; then
  echo "scripts/config.local.sh がありません。config.local.sh.example を写して値を入れてください。" >&2
  exit 1
fi
# shellcheck source=/dev/null
source "$LOCAL_CONFIG"
: "${DEVICE_ID:?config.local.sh に DEVICE_ID がありません}"
: "${DEVELOPMENT_TEAM:?config.local.sh に DEVELOPMENT_TEAM がありません}"
: "${BASE_URL:?config.local.sh に BASE_URL がありません}"
