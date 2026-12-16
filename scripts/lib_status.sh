#!/bin/bash
# 端末の確認・状態の記録・ログの掃除・端末の共有ロック。config.sh の後に source する。jq が要る。

STATUS_FILE_LOCAL="$LOG_DIR/device_status.json"
# 同じ端末を使うほかのアプリの再ビルドと重ならないためのロック
DEVICE_LOCK="$HOME/Library/Caches/ios-device-rebuild.lock"

device_reachable() {
  DEVICE_STATE=$(xcrun devicectl device info details --device "$DEVICE_ID" 2>>"$LOG_FILE" | grep -m1 "Device State:" | sed 's/.*Device State: *//' || true)
  [[ "$DEVICE_STATE" == "connected" || "$DEVICE_STATE" == "available"* ]]
}

prune_old_logs() {
  find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime +"${LOG_RETENTION_DAYS:-14}" -delete 2>/dev/null || true
}

# <mobileprovision> の期限（epoch 秒）。読めなければ 0。値は UTC
profile_expiry_epoch() {
  local expiration
  expiration=$(security cms -D -i "$1" 2>/dev/null | plutil -extract ExpirationDate raw -o - - 2>/dev/null || true)
  date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$expiration" +%s 2>/dev/null || echo 0
}

# 入れたアプリとウィジェットの署名のうち、早い方の期限を <ファイル> に残す。
# 読めないときはファイルを消す（日数だけで判断する。30分おきの再ビルドを続けさせない）。
record_installed_expiry() { # <MealLog.app> <ファイル>
  local earliest="" epoch p
  for p in "$1/embedded.mobileprovision" "$1/PlugIns/MealLogWidget.appex/embedded.mobileprovision"; do
    epoch=$(profile_expiry_epoch "$p")
    if (( epoch == 0 )); then
      rm -f "$2"
      echo "署名の期限を読めませんでした: $p" >> "$LOG_FILE"
      return 0
    fi
    if [[ -z "$earliest" ]] || (( epoch < earliest )); then earliest=$epoch; fi
  done
  echo "$earliest" > "$2"
}

# <ファイル> の期限まで残り <日数> 日以下（端数は切り捨て）なら 0。ファイルがなければ 1。
expiry_near() { # <ファイル> <日数>
  [[ -f "$1" ]] || return 1
  (( ($(cat "$1") - $(date +%s)) / 86400 <= $2 ))
}

# 取れたら 0。60分より古いロックは、壊れたものとして消す。
acquire_device_lock() {
  if [[ -d "$DEVICE_LOCK" && -n "$(find "$DEVICE_LOCK" -maxdepth 0 -mmin +60 2>/dev/null)" ]]; then
    rmdir "$DEVICE_LOCK" 2>/dev/null || true
  fi
  mkdir "$DEVICE_LOCK" 2>/dev/null || return 1
  trap 'rmdir "$DEVICE_LOCK" 2>/dev/null || true' EXIT
}

# update_and_push_status '<jq の式>' [jq の引数...]
update_and_push_status() {
  local filter="$1"
  shift
  [[ -f "$STATUS_FILE_LOCAL" ]] || echo '{}' > "$STATUS_FILE_LOCAL"
  local tmp
  tmp=$(mktemp)
  if jq "$@" "$filter" "$STATUS_FILE_LOCAL" > "$tmp"; then
    mv "$tmp" "$STATUS_FILE_LOCAL"
  else
    rm -f "$tmp"
    echo "状態ファイルを更新できませんでした。" >> "$LOG_FILE"
    return 0
  fi
  xcrun devicectl device copy to --device "$DEVICE_ID" --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" \
    --source "$STATUS_FILE_LOCAL" --destination Documents/meallog_status.json >> "$LOG_FILE" 2>&1 ||
    echo "状態の送信に失敗しました。" >> "$LOG_FILE"
}
