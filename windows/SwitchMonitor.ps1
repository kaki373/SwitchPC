# SwitchMonitor.ps1
# Dell U3219Q の入力を DDC/CI(VCP 0x60)で切り替える共通ロジック。
# 単体実行で「今すぐ1回切替」。ドットソースで関数だけ読み込みも可能。
#
#   今すぐ Mac(USB-C=27)へ:   powershell -ExecutionPolicy Bypass -File .\SwitchMonitor.ps1 -Target 27
#   今すぐ Windows(HDMI=17)へ: powershell -ExecutionPolicy Bypass -File .\SwitchMonitor.ps1 -Target 17
#   切替せず現状確認のみ:        powershell -ExecutionPolicy Bypass -File .\SwitchMonitor.ps1 -ReportOnly
#
# 対象は説明文に "U3219Q"(無ければ "Dell")を含む物理モニターを選ぶ(複数モニター誤爆対策)。

param(
    [int]$Target = 27,          # 27=USB-C=Mac / 17=HDMI=Windows / 15=DisplayPort
    [switch]$ReportOnly
)

# --- C# source: ASCII ONLY (PowerShell 5.1 reads scripts as ANSI; non-ASCII in C# breaks the compile) ---
$src = @"
using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;

public static class Mon {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct PHYSICAL_MONITOR {
        public IntPtr hPhysicalMonitor;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string szPhysicalMonitorDescription;
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int left, top, right, bottom; }
    delegate bool MonitorEnumProc(IntPtr hMonitor, IntPtr hdc, ref RECT lprcMonitor, IntPtr dwData);

    [DllImport("user32.dll")]
    static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr lprcClip, MonitorEnumProc lpfnEnum, IntPtr dwData);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, out uint count);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, uint count, [Out] PHYSICAL_MONITOR[] arr);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool GetVCPFeatureAndVCPFeatureReply(IntPtr h, byte vcp, out uint vcpType, out uint current, out uint max);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool SetVCPFeature(IntPtr h, byte vcp, uint value);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool DestroyPhysicalMonitors(uint count, [In] PHYSICAL_MONITOR[] arr);

    static List<IntPtr> EnumHmons() {
        var list = new List<IntPtr>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero,
            (IntPtr h, IntPtr hdc, ref RECT r, IntPtr d) => { list.Add(h); return true; }, IntPtr.Zero);
        return list;
    }

    // Find target physical monitor. Prefer description containing "U3219Q", fall back to "Dell".
    // Returns the matched handle plus its owning array (caller must DestroyPhysicalMonitors).
    static bool FindTarget(out IntPtr handle, out PHYSICAL_MONITOR[] owningArr, out uint owningCount, out string desc) {
        handle = IntPtr.Zero; owningArr = null; owningCount = 0; desc = null;
        IntPtr fbH = IntPtr.Zero; PHYSICAL_MONITOR[] fbArr = null; uint fbCnt = 0; string fbDesc = null;
        foreach (var hmon in EnumHmons()) {
            uint cnt;
            if (!GetNumberOfPhysicalMonitorsFromHMONITOR(hmon, out cnt) || cnt < 1) continue;
            var arr = new PHYSICAL_MONITOR[cnt];
            if (!GetPhysicalMonitorsFromHMONITOR(hmon, cnt, arr)) continue;
            for (int i = 0; i < cnt; i++) {
                string d = arr[i].szPhysicalMonitorDescription ?? "";
                if (d.IndexOf("U3219Q", StringComparison.OrdinalIgnoreCase) >= 0) {
                    handle = arr[i].hPhysicalMonitor; owningArr = arr; owningCount = cnt; desc = d;
                    return true;
                }
                if (fbArr == null && d.IndexOf("Dell", StringComparison.OrdinalIgnoreCase) >= 0) {
                    fbH = arr[i].hPhysicalMonitor; fbArr = arr; fbCnt = cnt; fbDesc = d;
                }
            }
            if (fbArr != arr) DestroyPhysicalMonitors(cnt, arr);
        }
        if (fbArr != null) {
            handle = fbH; owningArr = fbArr; owningCount = fbCnt; desc = fbDesc;
            return true;
        }
        return false;
    }

    public static string ReadInput(out uint current, out uint max) {
        current = 0; max = 0;
        IntPtr h; PHYSICAL_MONITOR[] arr; uint cnt; string desc;
        if (!FindTarget(out h, out arr, out cnt, out desc)) return null;
        uint t;
        GetVCPFeatureAndVCPFeatureReply(h, 0x60, out t, out current, out max);
        DestroyPhysicalMonitors(cnt, arr);
        return desc;
    }

    // Switch input. Returns matched description on success, null if no target found.
    public static string SetInput(uint value) {
        IntPtr h; PHYSICAL_MONITOR[] arr; uint cnt; string desc;
        if (!FindTarget(out h, out arr, out cnt, out desc)) return null;
        SetVCPFeature(h, 0x60, value);
        DestroyPhysicalMonitors(cnt, arr);
        return desc;
    }
}
"@

if (-not ("Mon" -as [type])) { Add-Type -TypeDefinition $src -Language CSharp }

function Get-InputName([int]$v) {
    switch ($v) {
        27 { "USB-C = Mac" }
        17 { "HDMI = Windows" }
        15 { "DisplayPort" }
        default { "code $v" }
    }
}

# Run the switch only when invoked directly (skip when dot-sourced).
if ($MyInvocation.InvocationName -ne '.') {
    [uint32]$cur = 0; [uint32]$max = 0
    $desc = [Mon]::ReadInput([ref]$cur, [ref]$max)
    if (-not $desc) { Write-Host "Target monitor not found (no DDC/CI or no U3219Q/Dell match)"; exit 1 }
    $low = $cur -band 0xFF
    Write-Host ("Target: {0}  current input(low byte)={1} ({2})" -f $desc, $low, (Get-InputName $low))
    if ($ReportOnly) { exit 0 }

    $d2 = [Mon]::SetInput([uint32]$Target)
    if ($d2) { Write-Host ("Sent switch command to {0}: {1} (={2})" -f $d2, $Target, (Get-InputName $Target)) }
    else { Write-Host "Switch failed"; exit 1 }
}
