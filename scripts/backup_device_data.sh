#!/bin/bash
# 端末にしかないデータ（送信待ちの記録 default.store と、写真 Outbox/）を Mac に写す。
# rebuild_and_install.sh が呼ぶ（30分おき）。前の成功から BACKUP_INTERVAL_HOURS たつまでは何もしない。
# 置き場所は Mac の BACKUP_DIR（リポジトリの外。実際の食事の写真が入るのでコミットしない）。
# --force で間隔の確認を飛ばす。戻すときは restore_device_data.sh。

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"

BACKUP_INTERVAL_HOURS=6
BACKUP_GENERATIONS=3
BACKUP_DIR="${BACKUP_DIR:-$HOME/Library/Application Support/MealLogBackup}"
SOURCE_PATH="Library/Application Support"
FORCE=false
[[ "${1:-}" == "--force" ]] && FORCE=true

mkdir -p "$LOG_DIR" "$BACKUP_DIR"
LOG_FILE="${LOG_FILE:-$LOG_DIR/backup_$(date +%Y%m%d_%H%M%S).log}"
source "$SCRIPT_DIR/lib_status.sh"

STAMP_FILE="$BACKUP_DIR/last_success"
if ! $FORCE && [[ -f "$STAMP_FILE" ]]; then
  ELAPSED_HOURS=$(( ($(date +%s) - $(cat "$STAMP_FILE")) / 3600 ))
  if (( ELAPSED_HOURS < BACKUP_INTERVAL_HOURS )); then exit 0; fi
fi

device_reachable || { echo "バックアップ: 端末に届きません（state: ${DEVICE_STATE:-unknown}）。" >> "$LOG_FILE"; exit 0; }
acquire_device_lock || { echo "バックアップ: 他の処理が端末を使っています。次の回にやり直します。" >> "$LOG_FILE"; exit 0; }

NAME="$(date +%Y%m%d_%H%M%S)"
WORK="$BACKUP_DIR/.tmp_$NAME"
rm -rf "$BACKUP_DIR"/.tmp_*
mkdir -p "$WORK"

if ! xcrun devicectl device copy from --device "$DEVICE_ID" --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" \
  --source "$SOURCE_PATH" --destination "$WORK/data" >> "$LOG_FILE" 2>&1; then
  echo "バックアップ: 取り出しに失敗しました（アプリが入っていない可能性）。" >> "$LOG_FILE"
  rm -rf "$WORK"
  exit 1
fi

# 取り出せたものだけを世代として残す（失敗で古い世代を消さない）
mv "$WORK" "$BACKUP_DIR/$NAME"
date +%s > "$STAMP_FILE"
# 新しい順に BACKUP_GENERATIONS 件だけ残す
ls -1d "$BACKUP_DIR"/[0-9]*_[0-9]* 2>/dev/null | sort -r | tail -n +"$((BACKUP_GENERATIONS + 1))" | while read -r old; do rm -rf "$old"; done
echo "バックアップ: $BACKUP_DIR/$NAME に保存しました。" >> "$LOG_FILE"
