# Diagnose-DDC.ps1
# DDC/CI 診断: モニターを列挙し、現在の入力ソース(VCP 0x60)を「読むだけ」。
# 入力を切り替えないので、Windows のキーボードを失うことはない。
# 実行: powershell -ExecutionPolicy Bypass -File .\Diagnose-DDC.ps1

$src = @"
using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;

public static class DDC {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct PHYSICAL_MONITOR {
        public IntPtr hPhysicalMonitor;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
        public string szPhysicalMonitorDescription;
    }

    [DllImport("user32.dll")]
    static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr lprcClip, MonitorEnumProc lpfnEnum, IntPtr dwData);
    delegate bool MonitorEnumProc(IntPtr hMonitor, IntPtr hdc, ref RECT lprcMonitor, IntPtr dwData);

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int left, top, right, bottom; }

    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, out uint count);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, uint count, [Out] PHYSICAL_MONITOR[] arr);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool GetVCPFeatureAndVCPFeatureReply(IntPtr h, byte vcp, out uint vcpType, out uint current, out uint max);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool DestroyPhysicalMonitors(uint count, [In] PHYSICAL_MONITOR[] arr);

    public static List<string> Report() {
        var lines = new List<string>();
        var hmons = new List<IntPtr>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, (IntPtr h, IntPtr hdc, ref RECT r, IntPtr d) => { hmons.Add(h); return true; }, IntPtr.Zero);
        lines.Add("HMONITOR count: " + hmons.Count);
        int mi = 0;
        foreach (var hmon in hmons) {
            mi++;
            uint cnt;
            if (!GetNumberOfPhysicalMonitorsFromHMONITOR(hmon, out cnt) || cnt < 1) {
                lines.Add(string.Format("[HMON {0}] physical monitors: 0 (DDC/CI 不可?)", mi));
                continue;
            }
            var arr = new PHYSICAL_MONITOR[cnt];
            if (!GetPhysicalMonitorsFromHMONITOR(hmon, cnt, arr)) {
                lines.Add(string.Format("[HMON {0}] GetPhysicalMonitors 失敗 err={1}", mi, Marshal.GetLastWin32Error()));
                continue;
            }
            for (int i = 0; i < cnt; i++) {
                uint t, cur, mx;
                bool ok = GetVCPFeatureAndVCPFeatureReply(arr[i].hPhysicalMonitor, 0x60, out t, out cur, out mx);
                string desc = arr[i].szPhysicalMonitorDescription;
                if (ok)
                    lines.Add(string.Format("[HMON {0} / phys {1}] \"{2}\"  VCP0x60 現在={3} 最大={4}  ({5})",
                        mi, i, desc, cur, mx, InputName(cur)));
                else
                    lines.Add(string.Format("[HMON {0} / phys {1}] \"{2}\"  VCP0x60 読取失敗 err={3} (DDC/CI 非対応?)",
                        mi, i, desc, Marshal.GetLastWin32Error()));
            }
            DestroyPhysicalMonitors(cnt, arr);
        }
        return lines;
    }

    static string InputName(uint v) {
        switch (v) {
            case 27: return "USB-C = Mac";
            case 17: return "HDMI = このWindows";
            case 15: return "DisplayPort";
            default: return "コード " + v;
        }
    }
}
"@

Add-Type -TypeDefinition $src -Language CSharp
[DDC]::Report() | ForEach-Object { Write-Host $_ }
