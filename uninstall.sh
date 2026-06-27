#!/bin/bash
# switchpc アンインストーラ
set -euo pipefail
LABEL="com.zinc.switchpc"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

echo "==> 停止"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true

echo "==> LaunchAgent 削除"
rm -f "$PLIST"

echo "==> バイナリ削除"
rm -f "$HOME/.local/bin/switchpc"

echo "完了。(「入力監視」のリストに残った項目は手動で削除できます)"
