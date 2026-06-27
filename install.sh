#!/bin/bash
# switchpc インストーラ（.app バンドル版・TCC 安定化）
#   使い方:
#     ./install.sh           … もう一方の PC を HDMI(17)として登録
#     ./install.sh dp        … もう一方の PC を DisplayPort(15)
#     ./install.sh <数値>    … 任意の入力コード
#   環境変数 DEBUG=1 を付けると Ctrl 押下をログに出すデバッグ版になります。
set -euo pipefail
cd "$(dirname "$0")"

LABEL="com.zinc.switchpc"
APP="$HOME/Applications/SwitchPC.app"
EXEC="$APP/Contents/MacOS/switchpc"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
M1DDC="$(command -v m1ddc || echo /opt/homebrew/bin/m1ddc)"
DBG="${DEBUG:-0}"

case "${1:-hdmi}" in
  dp|DP|displayport)  OTHER=15 ;;
  hdmi|HDMI|"")       OTHER=17 ;;
  *[!0-9]*)           echo "不明な引数: $1"; exit 1 ;;
  *)                  OTHER="$1" ;;
esac
MAC=27

echo "==> ビルド"
swiftc -O switchpc.swift -o switchpc

echo "==> .app バンドル作成: $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp -f switchpc "$EXEC"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$LABEL</string>
  <key>CFBundleName</key><string>SwitchPC</string>
  <key>CFBundleExecutable</key><string>switchpc</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF

echo "==> 署名(ad-hoc, 安定 bundle ID)"
codesign --force --sign - --identifier "$LABEL" "$APP"

echo "==> LaunchAgent 作成: $PLIST  (Mac=$MAC / もう一方=$OTHER / DEBUG=$DBG)"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$EXEC</string></array>
  <key>EnvironmentVariables</key><dict>
    <key>SWITCHPC_MAC</key><string>$MAC</string>
    <key>SWITCHPC_OTHER</key><string>$OTHER</string>
    <key>SWITCHPC_INTERVAL</key><string>0.5</string>
    <key>SWITCHPC_M1DDC</key><string>$M1DDC</string>
    <key>SWITCHPC_DEBUG</key><string>$DBG</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>/tmp/switchpc.log</string>
  <key>StandardErrorPath</key><string>/tmp/switchpc.log</string>
</dict></plist>
EOF

echo "==> 起動"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
sleep 1
launchctl bootstrap "gui/$(id -u)" "$PLIST"

cat <<MSG

==> 完了

【重要】古い許可をリセットしたので、もう一度だけ「入力監視」を許可してください:
  1. システム設定 → プライバシーとセキュリティ → 入力監視
  2. 古い "switchpc" の項目があれば − で削除
  3. "SwitchPC"(または switchpc)を ON にする
     出てこなければ Ctrl を一度押すと登録されます
使い方: Ctrl を素早く2回 → Mac ⇄ もう一方の PC
ログ:   tail -f /tmp/switchpc.log
MSG
