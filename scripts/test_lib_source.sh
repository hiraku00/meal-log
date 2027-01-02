#!/bin/bash
# lib_source.sh のテスト。作り物のリポジトリだけを使う（端末・GitHub・通知には触らない）。
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
LOG_FILE="$TMP/log"
source "$SCRIPT_DIR/lib_source.sh"
SHOWN=0
show_notification() { SHOWN=$((SHOWN + 1)); }

check() { # <名前> <期待> <実際>
  if [[ "$2" != "$3" ]]; then echo "NG $1: 期待「$2」 実際「$3」"; exit 1; fi
  echo "ok $1"
}
commit() { git -C "$1" -c user.name=test -c user.email=test@example.com commit -qam "$2"; }

git init -q -b main "$TMP/remote"
echo v1 > "$TMP/remote/app.txt"
git -C "$TMP/remote" add -A
commit "$TMP/remote" v1
git clone -q "$TMP/remote" "$TMP/work"

# 別のブランチで作業中・未コミットの変更と新しいファイルがある
git -C "$TMP/work" switch -q -c wip
echo wip > "$TMP/work/app.txt"
echo wip > "$TMP/work/extra.txt"
echo v2 > "$TMP/remote/app.txt"
commit "$TMP/remote" v2

checkout_main "$TMP/work" "$TMP/src"
check "GitHub の新しい main を使う" v2 "$(cat "$TMP/src/app.txt")"
check "作業中のファイルを混ぜない" no "$([[ -e "$TMP/src/extra.txt" ]] && echo yes || echo no)"
check "作業フォルダの変更に触らない" wip "$(cat "$TMP/work/app.txt")"
check "作業中のブランチを変えない" wip "$(git -C "$TMP/work" branch --show-current)"

touch "$TMP/src/old.txt"
mv "$TMP/remote" "$TMP/gone"
checkout_main "$TMP/work" "$TMP/src"
check "GitHub に届かなければ最後の main" v2 "$(cat "$TMP/src/app.txt")"
check "前の取り出しの残りを消す" no "$([[ -e "$TMP/src/old.txt" ]] && echo yes || echo no)"

git -C "$TMP/work" update-ref -d refs/remotes/origin/main
check "main が無ければ失敗" 1 "$(checkout_main "$TMP/work" "$TMP/src" && echo 0 || echo 1)"
check "失敗しても前の中身は残る" v2 "$(cat "$TMP/src/app.txt")"

notify_daily "$TMP/notice" a
notify_daily "$TMP/notice" b
check "同じ日は1回だけ知らせる" 1 "$SHOWN"
touch -t 202001010000 "$TMP/notice"
notify_daily "$TMP/notice" c
check "24時間たてばまた知らせる" 2 "$SHOWN"
