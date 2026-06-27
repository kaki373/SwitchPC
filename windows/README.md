# Windows 側:Ctrl×2 で Mac(USB-C)に戻す

Mac 側の `switchpc` と対になる、Windows 用の「戻す」ツール。
**Ctrl を素早く2回** 押すと、モニター入力を USB-C(=Mac)に切り替えます。

DDC/CI を Windows 標準の `dxva2.dll` 経由で直接送るので**追加ソフトは不要**(AutoHotkey のみ)。

## セットアップ

1. [AutoHotkey v2](https://www.autohotkey.com/) をインストール
2. `SwitchToMac.ahk` を Windows PC にコピーしてダブルクリックで実行
3. 自動起動したい場合:`Win+R` → `shell:startup` で開くフォルダに
   `SwitchToMac.ahk`(またはそのショートカット)を入れる

## 使い方

- **Ctrl×2** → モニターが USB-C(Mac)に切り替わる(キーボード/マウスも Mac へ戻る ※OSDのUSB連動設定が前提)
- 切替先を変えるには `SwitchToMac.ahk` の `TARGET` を編集(USB-C=27 / HDMI=17 / DP=15)

## うまく動かないとき

- 入力は変わるがキーボードが Mac に戻らない → モニター OSD の「USB 上流 ↔ 入力」割り当て(KVM)が未設定。
  各入力に対応する USB 上流を割り当て直す(USB-C 入力→USB-C上流、HDMI 入力→USB-B上流)。
- DDC/CI が効かない → モニター OSD で「DDC/CI」が有効か確認。
- 代替手段:ダウンロード済みの **Dell Display Manager**(Windows 版)でも入力切替ショートカットを割り当て可能。

## Dell Display Manager を使う場合(代替)

ダウンロード済みの `DDMv1.50` を Windows にインストール →
入力ソース切替のショートカットキーを割り当てる方法でも「戻す」操作は可能です。
ただし Ctrl の2回連打(ダブルタップ)には非対応なので、操作感を揃えたいなら上の AHK 版を推奨。
