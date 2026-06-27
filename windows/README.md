# SwitchPC (Windows側) — Ctrl 2回連打で Mac に戻す

Dell U3219Q の内蔵KVMで Mac と共有している Windows 側のツール。
**Ctrl を素早く2回連打**すると、モニター入力を **USB-C(VCP 0x60 = 27 = Mac)** に切り替える。
Mac 側の「Windows(HDMI=17)へ切替」ツールと対になる「Macに戻す」機能。

追加ソフト不要。**Windows標準の PowerShell + `dxva2.dll`** だけで動く(AutoHotkey も不要)。

## ファイル

| ファイル | 役割 |
|---|---|
| `SwitchToMac_Resident.ps1` | 常駐本体。低レベルキーボードフックで Ctrl×2 を検知し DDC/CI で切替 |
| `Install-Startup.ps1` | ログイン時の自動起動を登録/解除(`shell:startup` に隠し起動VBSを設置) |
| `SwitchMonitor.ps1` | 手動で今すぐ1回切替/現状確認するユーティリティ |
| `Diagnose-DDC.ps1` | DDC/CI 診断(全モニターの現在入力を読むだけ・切替なし) |
| `SwitchToMac.ahk` | 代替案。AutoHotkey v2 を入れる場合のスクリプト(本来は不要) |

## 使い方

### 1. 動作確認(安全・切替なし)
```powershell
powershell -ExecutionPolicy Bypass -File .\Diagnose-DDC.ps1
# または対象だけ:
powershell -ExecutionPolicy Bypass -File .\SwitchMonitor.ps1 -ReportOnly
```
`Dell U3219Q ... current input(low byte)=17 (HDMI = Windows)` のように出れば DDC/CI OK。

### 2. 自動起動を登録
```powershell
powershell -ExecutionPolicy Bypass -File .\Install-Startup.ps1
```
次回サインインから常駐開始。今すぐ常駐するには表示される `wscript "...SwitchToMac.vbs"` を実行。

解除:
```powershell
powershell -ExecutionPolicy Bypass -File .\Install-Startup.ps1 -Uninstall
```

### 3. 手動で常駐を起動(コンソール表示・テスト用)
```powershell
powershell -ExecutionPolicy Bypass -File .\SwitchToMac_Resident.ps1
```
この状態で **Ctrl×2** → Mac に切り替わる。

### 4. 今すぐ1回だけ切替(キー操作なし)
```powershell
powershell -ExecutionPolicy Bypass -File .\SwitchMonitor.ps1 -Target 27   # Mac へ
powershell -ExecutionPolicy Bypass -File .\SwitchMonitor.ps1 -Target 17   # Windows へ
```

## 復帰方法(重要)
Mac に切り替えると、この Windows はキーボード/マウスを失う(Auto KVM 連動のため)。

- **Mac 側**で Ctrl×2 を押せば Windows(17)に戻る。
- それでも戻らないときは、**モニター本体の物理入力ボタン**で HDMI を選ぶ。

## 調整
- 切替先を変える: `-Target`(USB-C=27 / HDMI=17 / DP=15)。
- 連打判定のシビアさ: `-DoubleTapMs`(既定 400ms。誤爆するなら短く、反応しにくいなら長く)。
- 切替直後の再発火抑制: `-CooldownMs`(既定 1200ms)。
- ログを書かない: `-NoLog`。
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\SwitchToMac_Resident.ps1 -Target 27 -DoubleTapMs 350 -CooldownMs 1000
  ```
- 対象モニターは説明文に "U3219Q"(無ければ "Dell")を含むものを自動選択。複数モニターでも誤爆しない。

## 堅牢化(冗長性)
- **切替リトライ**: DDC は時々取りこぼすため `SetVCPFeature` を最大3回(150ms間隔)送る。
- **クールダウン + 再入防止**: 切替直後の多重発火や、切替処理の同時走行を抑止。
- **単一インスタンス**: 名前付きMutex(`Global\SwitchToMac_Resident`)で二重フックを防止。
- **ログ**: `switchtomac.log`(スクリプトと同じフォルダ)に起動と各切替結果を記録。200KB超で自動リセット。
  - 効かない時はこのログを見れば、二連打で `DoSwitch` が走ったか / `SetVCPFeature` の戻り値が分かる。

## 動作確認の記録(このDellでの実測)
- VCP 0x60 ケーパビリティ = `60(1B 0F 11 )` → 受付値は **27(USB-C) / 15(DP) / 17(HDMI)**。
- `SetVCPFeature(0x60, 27)` で現在値が 27 に変化(=Macへ切替)を確認済み。
- Ctrl×2 の物理キー検知、KVMのUSB連動(切替時にデバイス着脱音)も確認済み。
- 読み取り直後は監視値が一時的に 0 を返すことがある(過渡値で無害)。

## 仕組みメモ
- VCP `0x60`(Input Source)を `SetVCPFeature` で書き込む。Dell U3219Q は読み取り時 `0x1111`(=4369)のように上位バイトも返すが、**入力コードは下位バイト**(`0x11`=17)。書き込みは `27` をそのまま送ればよい。
- 切替処理はキーボードフックのコールバック内ではなく**別スレッド**で実行(`SetVCPFeature` が遅く、フックがタイムアウトで外れるのを防ぐため)。
- Ctrl 連打の間に他キーが入ると(Ctrl+C → Ctrl+V 等)カウントをリセットして誤爆を防止。
