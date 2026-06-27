# SwitchToMac_Resident.ps1
# 常駐本体: Ctrl を素早く2回連打すると、Dell U3219Q の入力を USB-C(27=Mac)へ切り替える。
# インストール不要(Windows標準の PowerShell + dxva2.dll のみ)。
#
# 手動起動(動作確認用・コンソール表示):
#   powershell -ExecutionPolicy Bypass -File .\SwitchToMac_Resident.ps1
# 自動起動は Install-Startup.ps1(shell:startup に隠し起動を登録)で。
#
# 調整:
#   -Target       切替先 (既定27=Mac / 17=Windows / 15=DP)
#   -DoubleTapMs  連打判定ミリ秒 (既定400)
#   -CooldownMs   切替後の再発火抑制ミリ秒 (既定1200)
#   -NoLog        ログファイルを書かない

param(
    [int]$Target = 27,
    [int]$DoubleTapMs = 400,
    [int]$CooldownMs = 1200,
    [switch]$NoLog
)

# 多重起動防止(自動起動 + 手動起動などで二重にフックされるのを防ぐ)
$createdNew = $false
$script:mutex = New-Object System.Threading.Mutex($true, 'Global\SwitchToMac_Resident', [ref]$createdNew)
if (-not $createdNew) {
    Write-Host "既に常駐中のため起動を中止します。"
    exit 0
}

$logPath = if ($NoLog) { '' } else { Join-Path $PSScriptRoot 'switchtomac.log' }

# --- C# source: ASCII ONLY (PS5.1 は ANSI 読みのため非ASCIIはコンパイルを壊す) ---
$src = @"
using System;
using System.Runtime.InteropServices;
using System.Collections.Generic;
using System.Threading;
using System.IO;

public static class Switcher {
    // ===== logging (size-capped) =====
    static string _log = "";
    static readonly object _logLock = new object();
    static void W(string s) {
        if (string.IsNullOrEmpty(_log)) return;
        try {
            lock (_logLock) {
                var fi = new FileInfo(_log);
                if (fi.Exists && fi.Length > 200000) File.WriteAllText(_log, "");
                File.AppendAllText(_log, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff") + " " + s + "\r\n");
            }
        } catch { }
    }

    // ===== DDC/CI =====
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
    static extern bool SetVCPFeature(IntPtr h, byte vcp, uint value);
    [DllImport("dxva2.dll", SetLastError = true)]
    static extern bool DestroyPhysicalMonitors(uint count, [In] PHYSICAL_MONITOR[] arr);

    static uint _target = 27;
    static int  _switchInFlight = 0;   // 0/1: 切替処理が走行中かどうか(再入防止)

    // 対象モニター(U3219Q優先, 無ければDell)に value を1回書き込む。
    // 戻り値: 0=対象なし / 1=書込成功 / -1=書込失敗(対象はあった)
    static int TrySetOnce(uint value) {
        var hmons = new List<IntPtr>();
        EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero,
            (IntPtr h, IntPtr hdc, ref RECT r, IntPtr d) => { hmons.Add(h); return true; }, IntPtr.Zero);

        IntPtr fbH = IntPtr.Zero; PHYSICAL_MONITOR[] fbArr = null; uint fbCnt = 0;
        int result = 0;
        foreach (var hmon in hmons) {
            uint cnt;
            if (!GetNumberOfPhysicalMonitorsFromHMONITOR(hmon, out cnt) || cnt < 1) continue;
            var arr = new PHYSICAL_MONITOR[cnt];
            if (!GetPhysicalMonitorsFromHMONITOR(hmon, cnt, arr)) continue;
            bool keep = false;
            for (int i = 0; i < cnt; i++) {
                string desc = arr[i].szPhysicalMonitorDescription ?? "";
                if (desc.IndexOf("U3219Q", StringComparison.OrdinalIgnoreCase) >= 0) {
                    bool ok = SetVCPFeature(arr[i].hPhysicalMonitor, 0x60, value);
                    DestroyPhysicalMonitors(cnt, arr);
                    if (fbArr != null) DestroyPhysicalMonitors(fbCnt, fbArr);
                    return ok ? 1 : -1;
                }
                if (fbArr == null && desc.IndexOf("Dell", StringComparison.OrdinalIgnoreCase) >= 0) {
                    fbH = arr[i].hPhysicalMonitor; fbArr = arr; fbCnt = cnt; keep = true;
                }
            }
            if (!keep) DestroyPhysicalMonitors(cnt, arr);
        }
        if (fbArr != null) {
            bool ok = SetVCPFeature(fbH, 0x60, value);
            DestroyPhysicalMonitors(fbCnt, fbArr);
            result = ok ? 1 : -1;
        }
        return result;
    }

    public static void DoSwitch() {
        // 同時に複数の切替が走らないように(クールダウンと二重の保険)
        if (Interlocked.Exchange(ref _switchInFlight, 1) == 1) return;
        try {
            W("DoSwitch start target=" + _target);
            int r = 0;
            for (int attempt = 1; attempt <= 3; attempt++) {
                r = TrySetOnce(_target);
                W("  attempt " + attempt + " -> " + (r == 1 ? "OK" : r == 0 ? "NO TARGET" : "WRITE FAILED err=" + Marshal.GetLastWin32Error()));
                if (r == 1) break;
                Thread.Sleep(150);
            }
            if (r != 1) W("DoSwitch GAVE UP (r=" + r + ")");
        } catch (Exception ex) {
            W("DoSwitch EX: " + ex.Message);
        } finally {
            Interlocked.Exchange(ref _switchInFlight, 0);
        }
    }

    // ===== Low-level keyboard hook =====
    const int WH_KEYBOARD_LL = 13;
    const int WM_KEYDOWN = 0x0100, WM_KEYUP = 0x0101, WM_SYSKEYDOWN = 0x0104, WM_SYSKEYUP = 0x0105;
    const int VK_LCONTROL = 0xA2, VK_RCONTROL = 0xA3;

    [StructLayout(LayoutKind.Sequential)]
    struct KBDLLHOOKSTRUCT { public uint vkCode; public uint scanCode; public uint flags; public uint time; public IntPtr dwExtraInfo; }
    delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr SetWindowsHookEx(int idHook, LowLevelKeyboardProc lpfn, IntPtr hMod, uint dwThreadId);
    [DllImport("user32.dll", SetLastError = true)]
    static extern bool UnhookWindowsHookEx(IntPtr hhk);
    [DllImport("user32.dll")]
    static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);
    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    static extern IntPtr GetModuleHandle(string lpModuleName);

    [StructLayout(LayoutKind.Sequential)]
    public struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int pt_x; public int pt_y; }
    [DllImport("user32.dll")] static extern int GetMessage(out MSG lpMsg, IntPtr hWnd, uint min, uint max);

    static LowLevelKeyboardProc _proc;   // GC回収防止のため保持
    static IntPtr _hook = IntPtr.Zero;
    static int  _doubleTapMs = 400;
    static int  _cooldownMs = 1200;
    static int  _lastCtrlTick = 0;
    static int  _cooldownUntil = 0;
    static bool _ctrlDown = false;       // ctrl押下中フラグ(オートリピート無視)

    static IntPtr HookProc(int nCode, IntPtr wParam, IntPtr lParam) {
        if (nCode >= 0) {
            int msg = (int)wParam;
            var kb = (KBDLLHOOKSTRUCT)Marshal.PtrToStructure(lParam, typeof(KBDLLHOOKSTRUCT));
            int vk = (int)kb.vkCode;
            bool isCtrl = (vk == VK_LCONTROL || vk == VK_RCONTROL);

            if (msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN) {
                if (isCtrl) {
                    if (!_ctrlDown) {            // 新規押下のみ(オートリピート除外)
                        _ctrlDown = true;
                        int now = Environment.TickCount;
                        if (now < _cooldownUntil) {
                            // 直前の切替直後は無視
                        } else if (_lastCtrlTick != 0 && (now - _lastCtrlTick) <= _doubleTapMs) {
                            _lastCtrlTick = 0;
                            _cooldownUntil = now + _cooldownMs;
                            ThreadPool.QueueUserWorkItem(delegate { DoSwitch(); });
                        } else {
                            _lastCtrlTick = now;
                        }
                    }
                } else {
                    // Ctrl以外が入ったら連打カウントを破棄(Ctrl+C→Ctrl+V等の誤爆防止)
                    _lastCtrlTick = 0;
                }
            } else if (msg == WM_KEYUP || msg == WM_SYSKEYUP) {
                if (isCtrl) _ctrlDown = false;
            }
        }
        return CallNextHookEx(_hook, nCode, wParam, lParam);
    }

    public static void Run(uint target, int doubleTapMs, int cooldownMs, string logPath) {
        _target = target;
        _doubleTapMs = doubleTapMs;
        _cooldownMs = cooldownMs;
        _log = logPath ?? "";
        _proc = new LowLevelKeyboardProc(HookProc);
        _hook = SetWindowsHookEx(WH_KEYBOARD_LL, _proc, GetModuleHandle(null), 0);
        if (_hook == IntPtr.Zero) {
            W("HOOK FAILED err=" + Marshal.GetLastWin32Error());
            throw new Exception("SetWindowsHookEx failed: " + Marshal.GetLastWin32Error());
        }
        W("HOOK INSTALLED ok target=" + _target + " doubleTapMs=" + _doubleTapMs + " cooldownMs=" + _cooldownMs);
        MSG m;
        while (GetMessage(out m, IntPtr.Zero, 0, 0) > 0) { }
        UnhookWindowsHookEx(_hook);
    }
}
"@

if (-not ("Switcher" -as [type])) { Add-Type -TypeDefinition $src -Language CSharp }

Write-Host ("常駐開始: Ctrl x2 で Dell U3219Q を入力 {0} へ切替 (判定 {1}ms / クールダウン {2}ms)" -f $Target, $DoubleTapMs, $CooldownMs)
if ($logPath) { Write-Host ("ログ: {0}" -f $logPath) }
Write-Host "終了するには このウィンドウを閉じる / Ctrl+C"
[Switcher]::Run([uint32]$Target, [int]$DoubleTapMs, [int]$CooldownMs, [string]$logPath)
