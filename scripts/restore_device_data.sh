#!/bin/bash
# backup_device_data.sh で Mac に写した送信待ちのデータを、端末のアプリへ戻す。
# 使い方: restore_device_data.sh [世代の名前（省略すると最新）]
# 先に rebuild_and_install.sh --force でアプリを入れ、アプリは閉じておく（開いていると上書きが壊れる）。
# 端末の既存の Application Support は上書きされるので、端末に新しい送信待ちがあるときは使わない。

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/config.sh"

BACKUP_DIR="${BACKUP_DIR:-$HOME/Library/Application Support/MealLogBackup}"
NAME="${1:-$(ls -1d "$BACKUP_DIR"/[0-9]*_[0-9]* 2>/dev/null | sort -r | head -n 1 | xargs -n1 basename)}"
SRC="$BACKUP_DIR/$NAME/data"
[[ -d "$SRC" ]] || { echo "バックアップがありません: $SRC" >&2; exit 1; }

echo "戻す元: $SRC"
find "$SRC/Outbox" -type f 2>/dev/null | wc -l | xargs echo "写真の数:"
for f in "$SRC"/*; do
  xcrun devicectl device copy to --device "$DEVICE_ID" --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" \
    --source "$f" --destination "Library/Application Support/$(basename "$f")"
done
echo "戻しました。アプリを開いてください。"
