# Install-Startup.ps1
# 常駐ツール(SwitchToMac_Resident.ps1)をログイン時に「隠し起動」で自動起動登録/解除する。
# コンソール窓を一切出さないため VBS ランチャを shell:startup に置く。
#
#   登録:   powershell -ExecutionPolicy Bypass -File .\Install-Startup.ps1
#   解除:   powershell -ExecutionPolicy Bypass -File .\Install-Startup.ps1 -Uninstall

param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$resident  = Join-Path $scriptDir 'SwitchToMac_Resident.ps1'
$startup   = [Environment]::GetFolderPath('Startup')
$vbsPath   = Join-Path $startup 'SwitchToMac.vbs'

if ($Uninstall) {
    if (Test-Path $vbsPath) { Remove-Item $vbsPath -Force; Write-Host "解除しました: $vbsPath" }
    else { Write-Host "登録は見つかりませんでした: $vbsPath" }
    # 起動中の常駐プロセスがあれば止める(本スクリプト由来のみ)
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
        Where-Object { $_.CommandLine -like '*SwitchToMac_Resident.ps1*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force; Write-Host "停止: PID $($_.ProcessId)" }
    return
}

if (-not (Test-Path $resident)) { throw "常駐本体が見つかりません: $resident" }

# 隠し起動 VBS を生成(絶対パス埋め込み)
# VBScript の文字列内ダブルクオートは "" にエスケープする必要がある
$cmd = 'powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""' + $resident + '""'
$vbs = @"
' 自動生成: SwitchToMac 常駐ツールを非表示で起動
Set sh = CreateObject("WScript.Shell")
sh.Run "$cmd", 0, False
"@
# VBS は ANSI/Shift-JIS が無難
[System.IO.File]::WriteAllText($vbsPath, $vbs, [System.Text.Encoding]::Default)
Write-Host "自動起動を登録しました:"
Write-Host "  $vbsPath"
Write-Host "  -> $resident"
Write-Host ""
Write-Host "今すぐ常駐を開始するには、下を実行(またはサインインし直し):"
Write-Host "  wscript `"$vbsPath`""
