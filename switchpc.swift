// switchpc — Ctrl キー2回連打で Dell モニターの入力(PC)を切り替える
//
// しくみ:
//   CGEventTap(listenOnly) で flagsChanged を監視し、Ctrl が「押された瞬間」を検出。
//   一定時間内(既定 0.4 秒)に2回押されたら m1ddc で入力ソースをトグルする。
//
// 設定(環境変数。LaunchAgent の plist で指定):
//   SWITCHPC_MAC      … この Mac の入力コード        (既定 27 = USB-C)
//   SWITCHPC_OTHER    … もう一方の PC の入力コード    (既定 17 = HDMI / DP にするなら 15)
//   SWITCHPC_INTERVAL … 2回連打とみなす間隔(秒)     (既定 0.4)
//   SWITCHPC_M1DDC    … m1ddc のパス                 (既定 /opt/homebrew/bin/m1ddc)
//
// Dell U3219Q の主な入力コード(VCP 0x60):
//   USB-C = 27 (0x1B) / HDMI = 17 (0x11) / DisplayPort = 15 (0x0F)

import Cocoa
import CoreGraphics

// MARK: - 設定読み込み
let env = ProcessInfo.processInfo.environment
let macInput        = Int(env["SWITCHPC_MAC"] ?? "")      ?? 27
let otherInput      = Int(env["SWITCHPC_OTHER"] ?? "")    ?? 17
let doubleTapWindow = Double(env["SWITCHPC_INTERVAL"] ?? "") ?? 0.4
let m1ddcPath       = env["SWITCHPC_M1DDC"] ?? "/opt/homebrew/bin/m1ddc"
let debug           = (env["SWITCHPC_DEBUG"] ?? "") == "1"

// MARK: - 状態
var lastCtrlPress: CFTimeInterval = 0
var ctrlWasDown = false
let switchQueue = DispatchQueue(label: "switchpc.ddc")   // DDC 通信は別スレッドで(タップを止めない)
var switching = false
var lastSetInput = macInput   // 直近に自分が設定した入力(読取失敗時のフォールバック判定用。起動時は Mac 想定)
let validInputs: Set<Int> = [macInput, otherInput]

func log(_ msg: String) {
    FileHandle.standardError.write(("[switchpc] " + msg + "\n").data(using: .utf8)!)
}

// MARK: - m1ddc 実行
@discardableResult
func runM1ddc(_ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: m1ddcPath)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch {
        log("m1ddc 実行失敗: \(error.localizedDescription)")
        return ""
    }
    p.waitUntilExit()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    return String(data: data, encoding: .utf8)?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
}

// 現在の入力を読む。切替直後は 0 など不正値を返すことがあるので、
// 有効値(macInput / otherInput)が得られるまで数回リトライする。
func readInput(retries: Int = 4) -> Int? {
    for _ in 0...retries {
        if let v = Int(runM1ddc(["get", "input"])), validInputs.contains(v) {
            return v
        }
        usleep(120_000)   // 0.12s
    }
    return nil
}

// MARK: - 入力トグル
func toggleInput() {
    switchQueue.async {
        if switching { return }
        switching = true
        defer { switching = false }

        let current = readInput()
        let target: Int
        switch current {
        case macInput:   target = otherInput
        case otherInput: target = macInput
        default:         // 読取失敗(0等)。自分の直近設定値から反転して判定
            target = (lastSetInput == macInput) ? otherInput : macInput
        }
        log("入力切替: 現在=\(current.map(String.init) ?? "不明") → \(target)")

        // set を送り、反映されたか確認。ダメなら一度だけ再送。
        _ = runM1ddc(["set", "input", "\(target)"])
        lastSetInput = target
        usleep(400_000)
        if readInput(retries: 2) != target {
            _ = runM1ddc(["set", "input", "\(target)"])
        }
    }
}

// MARK: - イベントタップ
func handleFlagsChanged(_ event: CGEvent) {
    let ctrlDown = event.flags.contains(.maskControl)
    defer { ctrlWasDown = ctrlDown }

    // 「押された瞬間」(up→down の遷移)だけを見る
    guard ctrlDown, !ctrlWasDown else { return }

    if debug { log("Ctrl 押下を検知") }
    let now = CACurrentMediaTime()
    if now - lastCtrlPress <= doubleTapWindow {
        lastCtrlPress = 0          // 連続トリガー防止
        toggleInput()
    } else {
        lastCtrlPress = now
    }
}

let tapCallback: CGEventTapCallBack = { _, type, event, _ in
    switch type {
    case .flagsChanged:
        handleFlagsChanged(event)
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        if let tap = globalTap { CGEvent.tapEnable(tap: tap, enable: true) }
    default:
        break
    }
    return Unmanaged.passUnretained(event)   // listenOnly なのでイベントは素通し
}

var globalTap: CFMachPort?

func startTap() {
    // 入力監視(ListenEvent)の許可状態を確認・要求
    let trusted = CGPreflightListenEventAccess()
    log("入力監視の許可 = \(trusted)")
    if !trusted {
        log("許可を要求します(システム設定 → 入力監視 で SwitchPC を ON にしてください)")
        CGRequestListenEventAccess()
    }

    let mask: CGEventMask = (1 << CGEventType.flagsChanged.rawValue)
    guard let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap,
        place: .headInsertEventTap,
        options: .listenOnly,
        eventsOfInterest: mask,
        callback: tapCallback,
        userInfo: nil
    ) else {
        log("イベントタップを作成できません。システム設定 → プライバシーとセキュリティ → 「入力監視」で switchpc を許可してください。")
        exit(1)
    }
    globalTap = tap
    let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    log("起動しました(Mac=\(macInput) / もう一方=\(otherInput) / 連打間隔=\(doubleTapWindow)s)。Ctrl を素早く2回押すと切り替わります。")
}

startTap()
CFRunLoopRun()
