; SwitchToMac.ahk — Windows 側:Ctrl を素早く2回押すとモニター入力を USB-C(Mac)に戻す
; 必要: AutoHotkey v2  (https://www.autohotkey.com/)
;
; 仕組み: DDC/CI(VCP 0x60 = 入力切替)を Windows 標準の dxva2.dll 経由で直接送る。
;         追加ソフト不要。Mac 側 switchpc と対になる「戻す」ボタン。
;
; 入力コード(DELL U3219Q): USB-C=27 / HDMI=17 / DisplayPort=15
; → 既定は「USB-C(27=Mac)に切替」。HDMI に戻したい用途なら TARGET を 17 に。

#Requires AutoHotkey v2.0
#SingleInstance Force

TARGET        := 27     ; 切替先の入力コード(27 = USB-C = Mac)
DOUBLE_TAP_MS := 400    ; この時間内に2回押されたら発火

global lastCtrl := 0

~LControl:: TapCtrl()
~RControl:: TapCtrl()

TapCtrl() {
    global lastCtrl, DOUBLE_TAP_MS, TARGET
    now := A_TickCount
    if (now - lastCtrl <= DOUBLE_TAP_MS) {
        lastCtrl := 0
        SetMonitorInput(TARGET)
    } else {
        lastCtrl := now
    }
}

; プライマリモニターに VCP 0x60 = value を送る
SetMonitorInput(value) {
    hmon := DllCall("MonitorFromWindow", "ptr", 0, "uint", 2, "ptr")  ; 2 = MONITOR_DEFAULTTOPRIMARY
    count := 0
    if !DllCall("dxva2\GetNumberOfPhysicalMonitorsFromHMONITOR", "ptr", hmon, "uint*", &count) || count < 1
        return
    ; PHYSICAL_MONITOR = HANDLE(ptr) + WCHAR szPhysicalMonitorDescription[128]
    size := A_PtrSize + 256
    buf := Buffer(size * count, 0)
    if !DllCall("dxva2\GetPhysicalMonitorsFromHMONITOR", "ptr", hmon, "uint", count, "ptr", buf)
        return
    hPhysical := NumGet(buf, 0, "ptr")
    DllCall("dxva2\SetVCPFeature", "ptr", hPhysical, "uchar", 0x60, "uint", value)
    DllCall("dxva2\DestroyPhysicalMonitors", "uint", count, "ptr", buf)
}
