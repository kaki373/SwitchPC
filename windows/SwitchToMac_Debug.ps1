# SwitchToMac_Debug.ps1 — 検知だけログに記録(モニター切替はしない・安全)
param([int]$DoubleTapMs = 400, [string]$Log = "D:\webui\ClaudeCode\SwitchPC\_hooklog.txt")

"START $(Get-Date -Format o)" | Out-File $Log -Encoding utf8

$src = @"
using System;
using System.Runtime.InteropServices;
using System.IO;

public static class Dbg {
    const int WH_KEYBOARD_LL = 13;
    const int WM_KEYDOWN = 0x0100, WM_KEYUP = 0x0101, WM_SYSKEYDOWN = 0x0104, WM_SYSKEYUP = 0x0105;
    const int VK_LCONTROL = 0xA2, VK_RCONTROL = 0xA3;

    [StructLayout(LayoutKind.Sequential)]
    struct KBDLLHOOKSTRUCT { public uint vkCode; public uint scanCode; public uint flags; public uint time; public IntPtr dwExtraInfo; }
    delegate IntPtr LowLevelKeyboardProc(int nCode, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll", SetLastError = true)]
    static extern IntPtr SetWindowsHookEx(int idHook, LowLevelKeyboardProc lpfn, IntPtr hMod, uint dwThreadId);
    [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr hhk, int nCode, IntPtr wParam, IntPtr lParam);
    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    static extern IntPtr GetModuleHandle(string lpModuleName);
    [DllImport("kernel32.dll")] static extern bool Beep(uint freq, uint dur);
    [StructLayout(LayoutKind.Sequential)]
    public struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x; public int y; }
    [DllImport("user32.dll")] static extern int GetMessage(out MSG lpMsg, IntPtr hWnd, uint min, uint max);

    static LowLevelKeyboardProc _proc;
    static IntPtr _hook;
    static int _ms = 400, _last = 0; static bool _down = false;
    static string _log;

    static void W(string s){ try { File.AppendAllText(_log, DateTime.Now.ToString("HH:mm:ss.fff")+" "+s+"\r\n"); } catch {} }

    static IntPtr HookProc(int nCode, IntPtr wParam, IntPtr lParam) {
        if (nCode >= 0) {
            int msg = (int)wParam;
            var kb = (KBDLLHOOKSTRUCT)Marshal.PtrToStructure(lParam, typeof(KBDLLHOOKSTRUCT));
            int vk = (int)kb.vkCode;
            bool isCtrl = (vk == VK_LCONTROL || vk == VK_RCONTROL);
            if (msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN) {
                if (isCtrl) {
                    if (!_down) {
                        _down = true;
                        int now = Environment.TickCount;
                        W("CTRL down vk=0x"+vk.ToString("X"));
                        Beep(700, 60);
                        if (_last != 0 && (now - _last) <= _ms) { _last = 0; W(">>> DETECT double-tap (would switch to Mac)"); Beep(1400, 300); }
                        else _last = now;
                    }
                } else { W("other key vk=0x"+vk.ToString("X")+" -> reset"); _last = 0; }
            } else if (msg == WM_KEYUP || msg == WM_SYSKEYUP) {
                if (isCtrl) _down = false;
            }
        }
        return CallNextHookEx(_hook, nCode, wParam, lParam);
    }

    public static void Run(int ms, string log) {
        _ms = ms; _log = log;
        _proc = new LowLevelKeyboardProc(HookProc);
        _hook = SetWindowsHookEx(WH_KEYBOARD_LL, _proc, GetModuleHandle(null), 0);
        if (_hook == IntPtr.Zero) { W("HOOK FAILED err="+Marshal.GetLastWin32Error()); return; }
        W("HOOK INSTALLED ok"); Beep(500,120); Beep(900,120);
        MSG m; while (GetMessage(out m, IntPtr.Zero, 0, 0) > 0) { }
    }
}
"@
Add-Type -TypeDefinition $src -Language CSharp
[Dbg]::Run([int]$DoubleTapMs, $Log)
