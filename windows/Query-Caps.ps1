# Query-Caps.ps1 — モニターのDDC/CIケーパビリティ文字列を取得(読み取りのみ・安全)
# VCP 0x60(入力ソース)が受け付ける値の一覧を確認する。
$src = @"
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Collections.Generic;

public static class Caps {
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
    static extern bool GetCapabilitiesStringLength(IntPtr h, out uint len);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool CapabilitiesRequestAndCapabilitiesReply(IntPtr h, StringBuilder buf, uint len);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool GetVCPFeatureAndVCPFeatureReply(IntPtr h, byte vcp, out uint t, out uint cur, out uint max);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool DestroyPhysicalMonitors(uint count, [In] PHYSICAL_MONITOR[] arr);

    public static List<string> Run() {
        var outp = new List<string>();
        var hmons = new List<IntPtr>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero,
            (IntPtr h, IntPtr hdc, ref RECT r, IntPtr d) => { hmons.Add(h); return true; }, IntPtr.Zero);
        foreach (var hmon in hmons) {
            uint cnt;
            if (!GetNumberOfPhysicalMonitorsFromHMONITOR(hmon, out cnt) || cnt < 1) continue;
            var arr = new PHYSICAL_MONITOR[cnt];
            if (!GetPhysicalMonitorsFromHMONITOR(hmon, cnt, arr)) continue;
            for (int i = 0; i < cnt; i++) {
                string desc = arr[i].szPhysicalMonitorDescription ?? "";
                if (desc.IndexOf("U3219Q", StringComparison.OrdinalIgnoreCase) < 0 &&
                    desc.IndexOf("Dell", StringComparison.OrdinalIgnoreCase) < 0) continue;
                outp.Add("=== " + desc + " ===");
                uint t, cur, mx;
                if (GetVCPFeatureAndVCPFeatureReply(arr[i].hPhysicalMonitor, 0x60, out t, out cur, out mx))
                    outp.Add(string.Format("VCP 0x60 current=0x{0:X} ({0})  max=0x{1:X} ({1})", cur, mx));
                else
                    outp.Add("VCP 0x60 read failed err=" + Marshal.GetLastWin32Error());
                uint len;
                if (GetCapabilitiesStringLength(arr[i].hPhysicalMonitor, out len) && len > 0) {
                    var sb = new StringBuilder((int)len);
                    if (CapabilitiesRequestAndCapabilitiesReply(arr[i].hPhysicalMonitor, sb, len)) {
                        string caps = sb.ToString();
                        outp.Add("CAPS: " + caps);
                        int idx = caps.IndexOf("60(", StringComparison.OrdinalIgnoreCase);
                        if (idx >= 0) {
                            int end = caps.IndexOf(')', idx);
                            if (end > idx) outp.Add(">>> 0x60 supported values: " + caps.Substring(idx, end - idx + 1));
                        }
                    } else outp.Add("CAPS read failed err=" + Marshal.GetLastWin32Error());
                } else outp.Add("CAPS length failed err=" + Marshal.GetLastWin32Error());
            }
            DestroyPhysicalMonitors(cnt, arr);
        }
        return outp;
    }
}
"@
Add-Type -TypeDefinition $src -Language CSharp
[Caps]::Run() | ForEach-Object { Write-Host $_ }
