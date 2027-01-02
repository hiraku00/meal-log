#!/bin/bash
# 無料の Apple ID の署名（7日）が切れないように、再ビルドして実機へ入れ直す。
# launchd が30分おきに呼ぶ。前の成功から5日たつまでは何もしない（入れたアプリの署名の残りが2日以下なら待たない）。
# 入れるのは GitHub の main だけ。作業フォルダは見ない（作業中のコードを iPhone に入れない）。
# --force で日数の確認を飛ばす。--local は、作業フォルダの今のコードを試しに入れるとき（人が実行する）。
# `devicectl device uninstall` は絶対に使わない（端末の送信待ちが消える）。

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"

REBUILD_INTERVAL_DAYS=5
PROFILE_REFRESH_THRESHOLD_DAYS=2
PROFILE_DIR="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
STATE_FILE="$LOG_DIR/last_success"
# 端末に入っているアプリの署名の期限。Mac のプロファイルは、入れるのに失敗しても新しくなるので別に持つ
EXPIRY_FILE="$LOG_DIR/installed_expiry"
# 署名の残りがこれ以下（端数は切り捨て）なのに入れ直せていなければ知らせる
EXPIRY_NOTICE_DAYS=1
SOURCE_DIR="$HOME/Library/Caches/MealLogRebuild/source"
FAILURE_NOTICE="$LOG_DIR/notified_failure"
EXPIRY_NOTICE="$LOG_DIR/notified_expiry"
FORCE=false
LOCAL=false
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=true ;;
    --local) FORCE=true; LOCAL=true ;;
    *) echo "使い方: $0 [--force] [--local]" >&2; exit 2 ;;
  esac
done

mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/rebuild_$(date +%Y%m%d_%H%M%S).log"
echo "=== $(date) : check ===" >> "$LOG_FILE"
source "$SCRIPT_DIR/lib_status.sh"
source "$SCRIPT_DIR/lib_source.sh"
prune_old_logs

# 端末にしかないデータを Mac に写す（間隔の確認と端末のロックは中でやる。失敗しても再ビルドは続ける）
LOG_FILE="$LOG_FILE" "$SCRIPT_DIR/backup_device_data.sh" || true

if ! $FORCE && [[ -f "$STATE_FILE" ]]; then
  ELAPSED_DAYS=$(( ($(date +%s) - $(cat "$STATE_FILE")) / 86400 ))
  if (( ELAPSED_DAYS < REBUILD_INTERVAL_DAYS )) && ! expiry_near "$EXPIRY_FILE" "$PROFILE_REFRESH_THRESHOLD_DAYS"; then
    echo "前の成功から ${ELAPSED_DAYS} 日（${REBUILD_INTERVAL_DAYS} 日で再ビルド）。何もしません。" >> "$LOG_FILE"
    exit 0
  fi
fi

if expiry_near "$EXPIRY_FILE" "$EXPIRY_NOTICE_DAYS"; then
  notify_daily "$EXPIRY_NOTICE" "$(date -r "$(cat "$EXPIRY_FILE")" '+%-m月%-d日 %H:%M') に iPhone のアプリが開けなくなります。iPhone のロックを解除して Mac につないでください。"
fi

if ! device_reachable; then
  echo "端末に届きません（state: ${DEVICE_STATE:-unknown}）。次の回にやり直します。" >> "$LOG_FILE"
  exit 0
fi
if ! acquire_device_lock; then
  echo "他のアプリが再ビルド中です。次の回にやり直します。" >> "$LOG_FILE"
  exit 0
fi

report() {
  local extra="${2:-}"
  update_and_push_status ".lastRebuildAttemptAt = \$now | .lastRebuildResult = \$result | .rebuildIntervalDays = \$days$extra" \
    --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg result "$1" --argjson days "$REBUILD_INTERVAL_DAYS"
}
fail() {
  report "$1"
  echo "$1。次の回にやり直します。" >> "$LOG_FILE"
  local hint="ログ: $LOG_FILE"
  if grep -q "No Accounts" "$LOG_FILE"; then hint="Xcode の Settings → Accounts で Apple ID を確かめてください。"; fi
  notify_daily "$FAILURE_NOTICE" "iPhone に入れ直せませんでした（$1）。30分おきにやり直します。$hint"
  exit 1
}

if $LOCAL; then
  SOURCE_DIR="$PROJECT_DIR"
  echo "作業フォルダの今のコードをビルドします（--local）。" >> "$LOG_FILE"
else
  checkout_main "$PROJECT_DIR" "$SOURCE_DIR" || fail source_failed
fi
cd "$SOURCE_DIR"

# このアプリのプロファイルが期限切れ間近のときだけ消して、作り直させる
for f in "$PROFILE_DIR"/*.mobileprovision; do
  [[ -e "$f" ]] || continue
  APP_ID=$(security cms -D -i "$f" 2>/dev/null | plutil -extract Entitlements.application-identifier raw -o - - 2>/dev/null || true)
  [[ "$APP_ID" == *".$BUNDLE_ID" || "$APP_ID" == *".$BUNDLE_ID.widget" ]] || continue
  REMAINING_DAYS=$(( ($(profile_expiry_epoch "$f") - $(date +%s)) / 86400 ))
  if (( REMAINING_DAYS <= PROFILE_REFRESH_THRESHOLD_DAYS )); then
    echo "プロファイルの残り ${REMAINING_DAYS} 日。作り直します。" >> "$LOG_FILE"
    rm -f "$f"
  fi
done

BUILD_ARGS=(-project MealLog.xcodeproj -scheme MealLog -configuration Debug -destination "id=$DEVICE_ID"
  -allowProvisioningUpdates "DEVELOPMENT_TEAM=$DEVELOPMENT_TEAM")

xcodegen generate >> "$LOG_FILE" 2>&1 || fail generate_failed
xcodebuild "${BUILD_ARGS[@]}" build >> "$LOG_FILE" 2>&1 || fail build_failed

PRODUCTS_DIR=$(xcodebuild "${BUILD_ARGS[@]}" -showBuildSettings 2>>"$LOG_FILE" | sed -n 's/^ *TARGET_BUILD_DIR = //p' | head -n 1)
xcrun devicectl device install app --device "$DEVICE_ID" "$PRODUCTS_DIR/MealLog.app" >> "$LOG_FILE" 2>&1 || fail install_failed
record_installed_expiry "$PRODUCTS_DIR/MealLog.app" "$EXPIRY_FILE"

report success ' | .lastRebuildSuccessAt = $now'
"$SCRIPT_DIR/push_connection.sh" >> "$LOG_FILE" 2>&1 || echo "接続情報の送信に失敗しました。" >> "$LOG_FILE"

rm -f "$FAILURE_NOTICE" "$EXPIRY_NOTICE"
date +%s > "$STATE_FILE"
echo "=== $(date) : done ===" >> "$LOG_FILE"
