#!/bin/bash
# ビルドする main の取り出しと、Mac への通知。LOG_FILE を決めてから source する。

# <リポジトリ> の origin/main を <置き場所> に取り出す。作業フォルダ・ブランチ・未コミットの変更には触らず、混ぜない。
# GitHub に届かなければ、最後に取った origin/main を使う。取り出せなければ 1（前の中身は残す）。
checkout_main() { # <リポジトリ> <置き場所>
  local repo="$1" dest="$2"
  GIT_TERMINAL_PROMPT=0 git -C "$repo" -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=20 \
    fetch --quiet origin +refs/heads/main:refs/remotes/origin/main >> "$LOG_FILE" 2>&1 ||
    echo "GitHub から取れませんでした。最後に取った main を使います。" >> "$LOG_FILE"
  SOURCE_COMMIT=$(git -C "$repo" rev-parse --verify --quiet refs/remotes/origin/main) || return 1
  rm -rf "$dest.new"
  mkdir -p "$dest.new"
  if ! git -C "$repo" archive "$SOURCE_COMMIT" | tar -x -C "$dest.new"; then
    rm -rf "$dest.new"
    return 1
  fi
  rm -rf "$dest"
  mv "$dest.new" "$dest"
  echo "main の ${SOURCE_COMMIT:0:7} をビルドします。" >> "$LOG_FILE"
}

# 同じ問題を30分おきに知らせ続けないよう、<印のファイル> から24時間たつまでは出さない
notify_daily() { # <印のファイル> <本文>
  if [[ -f "$1" && -n "$(find "$1" -mmin -1440)" ]]; then return 0; fi
  echo "通知: $2" >> "$LOG_FILE"
  if show_notification "$2" >> "$LOG_FILE" 2>&1; then touch "$1"; fi
}

show_notification() {
  osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "食事アプリの自動再ビルド"' -e 'end run' "$1"
}
