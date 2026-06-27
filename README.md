# switchpc — Ctrl 2回連打で Dell モニターの PC を切り替える

DELL U3219Q の入力ソースを、キーボードの **Ctrl キー素早く2回連打** で
Mac ⇄ もう一方の PC に切り替えるツール(Apple Silicon / macOS 用)。

Windows 版 Dell Display Manager のホットキー機能に相当するものを、
macOS では DDC/CI(`m1ddc`)+ 常駐プログラムで実現しています。

## しくみ

- `m1ddc` がモニターに DDC/CI コマンド(VCP 0x60 = 入力切替)を送る
- `switchpc`(Swift製の常駐プログラム)が Ctrl の2回連打を検知して `m1ddc` を呼ぶ
- LaunchAgent でログイン時に自動起動

入力コード(DELL U3219Q):

| 接続     | コード |
|----------|--------|
| USB-C    | 27     |
| HDMI     | 17     |
| DisplayPort | 15  |

現状: この Mac = **USB-C(27)** / もう一方の PC = **HDMI(17)**(DP なら 15)。

## 必要なもの

```bash
brew install m1ddc      # 導入済み
```

## インストール

```bash
./install.sh            # もう一方を HDMI として登録
./install.sh dp         # もう一方を DisplayPort(15)として登録
```

初回のみ **「入力監視(Input Monitoring)」の許可** が必要です:

1. システム設定 → プライバシーとセキュリティ → 入力監視
2. `switchpc` を ON
   - 一覧に出ない場合は `~/.local/bin/switchpc` をターミナルで一度実行 →
     許可ダイアログを承認 → `Ctrl+C` → もう一度 `./install.sh`

## 使い方

- **Ctrl を素早く2回** → Mac ⇄ もう一方の PC を切り替え
- 現在の入力が Mac(27)ならもう一方へ、それ以外なら Mac に戻る自動判定

## 設定変更

`./install.sh dp` / `./install.sh hdmi` / `./install.sh <入力コード>` で切替先を変更。
連打間隔などは `~/Library/LaunchAgents/com.zinc.switchpc.plist` の
`EnvironmentVariables` を編集して再インストール。

| 環境変数 | 既定 | 意味 |
|----------|------|------|
| `SWITCHPC_MAC`      | 27  | この Mac の入力コード |
| `SWITCHPC_OTHER`    | 17  | もう一方の PC の入力コード |
| `SWITCHPC_INTERVAL` | 0.4 | 2回連打とみなす間隔(秒) |

## 動作確認・トラブルシュート

```bash
m1ddc get input                 # 現在の入力コードを表示
m1ddc set input 17              # 手動で HDMI に切替(テスト)
m1ddc set input 27              # USB-C(Mac)に戻す
tail -f /tmp/switchpc.log       # 常駐プログラムのログ
launchctl print gui/$(id -u)/com.zinc.switchpc | head   # 起動状態
```

## アンインストール

```bash
./uninstall.sh
```

## ⚠ キーボード/マウスをモニターの USB ハブ(KVM)で共有している場合

DDC で切替できるのは**映像入力だけ**。キーボード/マウスを動かす **USB 上流の連動は
モニター本体の設定**に依存します。これを設定しないと、切替後にキーボードが効きません
(実際に発生)。完全動作には次の2つが必要です。

### ① モニター OSD で「USB 上流 ↔ 映像入力」を割り当てる
U3219Q は各映像入力に使う USB 上流を割り当てでき、紐付ければ入力切替で USB ハブも一緒に移動します。

- モニター下部の**メニューボタン** → **USB**(USB Selection)
- **USB-C 入力 → USB-C 上流**、**HDMI 入力 → USB 上流(USB-B)** を割り当て
- 「**Auto KVM**」項目があれば有効化
- 「**DDC/CI**」が有効になっていることも確認

### ② 相手 PC 側にも「戻す」ツールを置く
Ctrl×2 を検知する常駐ソフトは「今キーボードを持っている PC」でしか動きません。
相手 PC に渡したら、相手 PC 側のツールで Mac(USB-C)に戻します。

→ Windows 用ツールを同梱: [`windows/SwitchToMac.ahk`](windows/README.md)(AutoHotkey v2、Ctrl×2 で USB-C に復帰)

### 全体の流れ
```
Mac で Ctrl×2  → 映像+USB が Windows へ(switchpc)
Win で Ctrl×2  → 映像+USB が Mac へ   (SwitchToMac.ahk)
```

> キーボードを **Mac 直結**にすれば②は不要(Mac は常に Ctrl を検知でき、Ctrl×2 で戻せる)。
> ただしその場合は相手 PC でそのキーボードが使えなくなります。
