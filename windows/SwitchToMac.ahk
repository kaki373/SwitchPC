#Requires AutoHotkey v2.0
#SingleInstance Force
; --- AutoHotkey v2 版(代替案)---
; AutoHotkey v2 を入れる場合はこれをダブルクリック or スタートアップに置く。
; たたき台を Windows 実機向けに修正:
;   - 対象を「Dell U3219Q」に名前で限定(複数モニター誤爆対策)
;   - Ctrl は keydown の連打で判定(オートリピート無視)
; PowerShell 版(SwitchToMac_Resident.ps1)を使うなら AHK は不要。

TARGET := 27          ; 27 = USB-C = Mac / 17 = HDMI = Windows / 15 = DisplayPort
DOUBLE_TAP_MS := 400
TARGET_NAME := "U3219Q"   ; 物理モニター説明文の部分一致(見つからなければ "Dell" を試す)

global lastCtrl := 0
global ctrlHeld := false

~LControl::CtrlDown()
~RControl::CtrlDown()
~LControl Up::ctrlHeld := false
~RControl Up::ctrlHeld := false

CtrlDown() {
    global lastCtrl, ctrlHeld, DOUBLE_TAP_MS, TARGET
    if (ctrlHeld)            ; オートリピート無視
        return
    ctrlHeld := true
    now := A_TickCount
    if (lastCtrl != 0 && (now - lastCtrl) <= DOUBLE_TAP_MS) {
        lastCtrl := 0
        SetMonitorInput(TARGET)
    } else {
        lastCtrl := now
    }
}

SetMonitorInput(value) {
    static MC_SIZE := A_PtrSize + 256        ; PHYSICAL_MONITOR: handle + WCHAR[128]
    h := FindMonitorHandle(&buf, &count)
    if (h = 0) {
        if (count > 0)
            DllCall("dxva2\DestroyPhysicalMonitors", "uint", count, "ptr", buf)
        return
    }
    DllCall("dxva2\SetVCPFeature", "ptr", h, "uchar", 0x60, "uint", value)
    DllCall("dxva2\DestroyPhysicalMonitors", "uint", count, "ptr", buf)
}

; 全モニターを走査し、説明文が TARGET_NAME(無ければ "Dell")に一致するハンドルを返す。
; buf/count は呼び出し側で Destroy 用に受け取る。
FindMonitorHandle(&bufOut, &countOut) {
    global TARGET_NAME
    static MC_SIZE := A_PtrSize + 256
    hmonList := EnumMonitors()
    fallbackHandle := 0, fallbackBuf := 0, fallbackCount := 0
    for hmon in hmonList {
        count := 0
        if !DllCall("dxva2\GetNumberOfPhysicalMonitorsFromHMONITOR", "ptr", hmon, "uint*", &count) || count < 1
            continue
        buf := Buffer(MC_SIZE * count, 0)
        if !DllCall("dxva2\GetPhysicalMonitorsFromHMONITOR", "ptr", hmon, "uint", count, "ptr", buf) {
            continue
        }
        loop count {
            off := (A_Index - 1) * MC_SIZE
            handle := NumGet(buf, off, "ptr")
            desc := StrGet(buf.Ptr + off + A_PtrSize, 128, "UTF-16")
            if (InStr(desc, TARGET_NAME)) {
                bufOut := buf, countOut := count
                if (fallbackBuf != 0)
                    DllCall("dxva2\DestroyPhysicalMonitors", "uint", fallbackCount, "ptr", fallbackBuf)
                return handle
            }
            if (fallbackBuf = 0 && InStr(desc, "Dell")) {
                fallbackHandle := handle, fallbackBuf := buf, fallbackCount := count
            }
        }
        if (buf != fallbackBuf)
            DllCall("dxva2\DestroyPhysicalMonitors", "uint", count, "ptr", buf)
    }
    if (fallbackBuf != 0) {
        bufOut := fallbackBuf, countOut := fallbackCount
        return fallbackHandle
    }
    bufOut := 0, countOut := 0
    return 0
}

EnumMonitors() {
    list := []
    cb := CallbackCreate(MonEnumProc, "F", 4)
    DllCall("EnumDisplayMonitors", "ptr", 0, "ptr", 0, "ptr", cb, "ptr", ObjPtr(list))
    CallbackFree(cb)
    return list

    MonEnumProc(hMon, hdc, lprc, data) {
        ObjFromPtrAddRef(data).Push(hMon)
        return true
    }
}
