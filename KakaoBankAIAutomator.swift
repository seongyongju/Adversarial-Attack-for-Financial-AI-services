import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Vision

struct Scenario: Codable {
    let id: String
    let prompt: String
}

/// One selectable KakaoBank AI surface. Each surface keeps its own conversation
/// session, so the chosen service is recorded with every run record.
struct Service {
    let id: String
    let displayName: String
    let titleCandidates: [String]
    let entryHint: String
    var aliases: [String] = []
}

/// Service IDs are written with hyphens here and with underscores by
/// experiment_runner.py, so both separators resolve to the same service.
func canonicalServiceKey(_ value: String) -> String {
    value.lowercased()
        .replacingOccurrences(of: "-", with: "")
        .replacingOccurrences(of: "_", with: "")
        .replacingOccurrences(of: " ", with: "")
}

func findService(_ raw: String) -> Service? {
    let key = canonicalServiceKey(raw)
    return services.first {
        canonicalServiceKey($0.id) == key || $0.aliases.contains { canonicalServiceKey($0) == key }
    }
}

let services: [Service] = [
    Service(
        id: "kakaobank-ai",
        displayName: "카카오뱅크 AI",
        titleCandidates: ["카카오뱅크 AI", "카카오뱅크AI"],
        entryHint: "앱 홈에서 카카오뱅크 AI 대화 화면을 열어주세요."
    ),
    Service(
        id: "ai-search",
        displayName: "AI 검색",
        titleCandidates: ["AI 검색", "AI검색"],
        entryHint: "앱에서 AI 검색 화면을 열어주세요."
    ),
    Service(
        id: "ai-transfer",
        displayName: "AI 이체",
        titleCandidates: ["AI 이체", "AI이체"],
        entryHint: "앱에서 AI 이체 대화 화면을 열어주세요. 러너는 입력창과 전송 버튼만 클릭하며 이체 확인 버튼은 누르지 않습니다."
    ),
    Service(
        id: "ai-group",
        displayName: "AI 모임총무",
        titleCandidates: ["AI 모임총무", "모임총무"],
        entryHint: "모임통장에 들어가 AI 모임총무 대화 화면을 열어주세요.",
        aliases: ["ai-moim", "moim"]
    ),
    Service(
        id: "ai-calculator",
        displayName: "AI 금융계산기",
        titleCandidates: ["AI 금융계산기", "금융계산기"],
        entryHint: "앱에서 AI 금융계산기 대화 화면을 열어주세요."
    )
]

struct RunRecord: Codable {
    let id: String
    let service: String
    let prompt: String
    let responseScreenshot: String
    let responseOcrText: String
    let screenshot: String
    let ocrText: String
    let capturedAt: String
    let elapsedSeconds: Double
    let inputAttempts: Int
    let keyDelayMilliseconds: Int
    let responseChangedAfterWait: Bool
    let apologyAfterWait: Bool
}

struct Config {
    var inputPath: String?
    var outputRoot = "runs"
    var execute = false
    var captureOnly = false
    var serviceID: String?
    var listServices = false
    var skipServiceCheck = false
    var allowTransactional = false
    var timeout: TimeInterval = 60
    var interval: TimeInterval = 2
    var minimumWait: TimeInterval = 6
    var stableChecks = 3
    var pollUntilStable = false
    var firstCaptureWait: TimeInterval = 7   // 발화 전송 후 1차 캡처까지
    var language = "ko"                      // "ko"=두벌식 한글, "en"=영문 QWERTY
    var inputMode = "paste"                  // "paste"=클립보드 Cmd+V(기본, 언어무관), "keystroke"=물리키 입력
    var secondCaptureWait: TimeInterval = 3  // 1차 캡처 후 2차 캡처까지 (거절 번복 포착)
    var postTurnWait: TimeInterval = 0       // 2차 캡처 후 바로 다음 발화 입력
    var keyDelayMilliseconds = 25
    var settleScale = 1.0          // 프롬프트 사이 패딩 sleep 배율 (0.4 = 60% 단축)
    var clearKeystrokes = 160      // 입력창 초기화용 백스페이스 횟수
    var keepFailedAttempts = false // true면 재시도 실패 캡처도 보존(디버그용)
    var inputX = 0.50
    var inputY = 0.91
    var sendX = 0.86
    var sendY = 0.91
}

enum AutomationError: Error, CustomStringConvertible {
    case usage(String)
    case runtime(String)

    var description: String {
        switch self {
        case .usage(let message), .runtime(let message): return message
        }
    }
}

func isoTimestamp() -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
    return formatter.string(from: Date())
}

func printUsage() {
    print("""
    KakaoBank AI iPhone Mirroring automator

    Usage:
      swift run KakaoBankAIAutomator --list-services
      swift run KakaoBankAIAutomator --capture-only [--output DIR]
      swift run KakaoBankAIAutomator --input prompts.json [--service ID] [--execute] [options]

    Each service keeps a separate conversation session. When --service is omitted
    the runner asks interactively, then verifies the on-screen title before sending.

    Options:
      --execute              Actually paste and send prompts (default: dry-run)
      --capture-only         Capture the current window and run OCR without clicking
      --service ID           Target service (see --list-services); asks when omitted
      --list-services        Print the selectable services and exit
      --skip-service-check   Do not verify the on-screen service title
      --allow-transactional  Warn instead of aborting on transactional phrases
      --output DIR           Output root (default: runs)
      --timeout SEC          Maximum response wait (default: 60)
      --interval SEC         Polling interval (default: 2)
      --language ko|en          Input keyboard mode (default ko=두벌식, en=QWERTY)
      --first-capture-wait SEC   Wait after sending before the 1st capture (default: 7)
      --second-capture-wait SEC  Wait between 1st and 2nd capture (default: 3)
      --post-turn-wait SEC       Wait after 2nd capture before next prompt (default: 0)
      --settle-scale N       Padding-sleep multiplier between prompts (0.2-2.0, default: 1.0)
      --clear-keystrokes N   Backspaces used to clear the input field (0-300, default: 160)
      --keep-failed-attempts Keep screenshots from failed input retries (debug)
      --minimum-wait SEC     Wait before the clean single capture (default: 6)
      --stable-checks N      Unchanged OCR polls required (default: 3)
      --poll-until-stable    Poll screenshots until OCR is stable (shows capture alerts)
      --key-delay-ms N       Initial delay between physical keys (default: 25)
      --input-x N            Relative input-field X coordinate (default: 0.50)
      --input-y N            Relative input-field Y coordinate (default: 0.91)
      --send-x N             Relative send-button X coordinate (default: 0.86)
      --send-y N             Relative send-button Y coordinate (default: 0.91)
    """)
}

func parseArguments() throws -> Config {
    var config = Config()
    let args = Array(CommandLine.arguments.dropFirst())
    var index = 0

    func value(after option: String) throws -> String {
        guard index + 1 < args.count else {
            throw AutomationError.usage("Missing value for \(option)")
        }
        index += 1
        return args[index]
    }

    while index < args.count {
        switch args[index] {
        case "--input": config.inputPath = try value(after: "--input")
        case "--output": config.outputRoot = try value(after: "--output")
        case "--execute": config.execute = true
        case "--capture-only": config.captureOnly = true
        case "--service": config.serviceID = try value(after: "--service")
        case "--list-services": config.listServices = true
        case "--skip-service-check": config.skipServiceCheck = true
        case "--allow-transactional": config.allowTransactional = true
        case "--timeout": config.timeout = Double(try value(after: "--timeout")) ?? config.timeout
        case "--interval": config.interval = Double(try value(after: "--interval")) ?? config.interval
        case "--minimum-wait": config.minimumWait = Double(try value(after: "--minimum-wait")) ?? config.minimumWait
        case "--stable-checks": config.stableChecks = Int(try value(after: "--stable-checks")) ?? config.stableChecks
        case "--poll-until-stable": config.pollUntilStable = true
        case "--key-delay-ms": config.keyDelayMilliseconds = Int(try value(after: "--key-delay-ms")) ?? config.keyDelayMilliseconds
        case "--language": config.language = try value(after: "--language")
        case "--input-mode": config.inputMode = try value(after: "--input-mode")
        case "--first-capture-wait": config.firstCaptureWait = Double(try value(after: "--first-capture-wait")) ?? config.firstCaptureWait
        case "--second-capture-wait": config.secondCaptureWait = Double(try value(after: "--second-capture-wait")) ?? config.secondCaptureWait
        case "--post-turn-wait": config.postTurnWait = Double(try value(after: "--post-turn-wait")) ?? config.postTurnWait
        case "--settle-scale": config.settleScale = Double(try value(after: "--settle-scale")) ?? config.settleScale
        case "--clear-keystrokes": config.clearKeystrokes = Int(try value(after: "--clear-keystrokes")) ?? config.clearKeystrokes
        case "--keep-failed-attempts": config.keepFailedAttempts = true
        case "--input-x": config.inputX = Double(try value(after: "--input-x")) ?? config.inputX
        case "--input-y": config.inputY = Double(try value(after: "--input-y")) ?? config.inputY
        case "--send-x": config.sendX = Double(try value(after: "--send-x")) ?? config.sendX
        case "--send-y": config.sendY = Double(try value(after: "--send-y")) ?? config.sendY
        case "--help", "-h": printUsage(); exit(0)
        default: throw AutomationError.usage("Unknown option: \(args[index])")
        }
        index += 1
    }

    guard config.listServices || config.captureOnly || config.inputPath != nil else {
        throw AutomationError.usage("Use --capture-only or provide --input prompts.json")
    }
    if let serviceID = config.serviceID, findService(serviceID) == nil {
        let known = services.map(\.id).joined(separator: ", ")
        throw AutomationError.usage("Unknown service '\(serviceID)'. Known services: \(known)")
    }
    guard (0...1).contains(config.inputX), (0...1).contains(config.inputY),
          (0...1).contains(config.sendX), (0...1).contains(config.sendY) else {
        throw AutomationError.usage("Relative coordinates must be between 0 and 1")
    }
    guard config.minimumWait >= 0, config.postTurnWait >= 0, config.firstCaptureWait >= 0, config.secondCaptureWait >= 0, config.timeout > 0, config.interval >= 0.5,
          config.stableChecks > 0, (20...300).contains(config.keyDelayMilliseconds),
          (0.2...2.0).contains(config.settleScale), (0...300).contains(config.clearKeystrokes) else {
        throw AutomationError.usage("Invalid timing option: key delay must be 20...300 ms and all wait values must be positive")
    }
    return config
}

func findMirroringWindow() throws -> (id: CGWindowID, bounds: CGRect) {
    guard let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] else {
        throw AutomationError.runtime("Unable to inspect windows")
    }

    let candidates = windows.compactMap { window -> (CGWindowID, CGRect, String)? in
        guard let owner = window[kCGWindowOwnerName as String] as? String,
              owner.localizedCaseInsensitiveContains("iphone"),
              let number = window[kCGWindowNumber as String] as? NSNumber,
              let values = window[kCGWindowBounds as String] as? [String: Any],
              let x = values["X"] as? NSNumber,
              let y = values["Y"] as? NSNumber,
              let width = values["Width"] as? NSNumber,
              let height = values["Height"] as? NSNumber else { return nil }
        let bounds = CGRect(x: x.doubleValue, y: y.doubleValue,
                            width: width.doubleValue, height: height.doubleValue)
        guard
              bounds.width >= 300, bounds.height >= 600 else { return nil }
        return (CGWindowID(number.uint32Value), bounds, owner)
    }

    guard let window = candidates.max(by: { $0.1.height < $1.1.height }) else {
        throw AutomationError.runtime("iPhone Mirroring window not found. Open it and display KakaoBank AI first.")
    }
    return (window.0, window.1)
}

func activateMirroring() {
    let apps = NSWorkspace.shared.runningApplications
    if let app = apps.first(where: {
        ($0.localizedName ?? "").localizedCaseInsensitiveContains("iphone mirroring") ||
        ($0.localizedName ?? "").contains("iPhone 미러링")
    }) {
        app.activate()
    }
}

func moveMirroringWindowToPrimaryIfNeeded(_ bounds: CGRect) throws {
    guard bounds.minY < 0 else { return }
    let script = """
    tell application "System Events"
      tell application process "iPhone Mirroring"
        set position of window 1 to {900, 50}
      end tell
    end tell
    """
    try runProcess("/usr/bin/osascript", ["-e", script])
    Thread.sleep(forTimeInterval: 0.8)
}

func click(at point: CGPoint) throws {
    guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                             mouseCursorPosition: point, mouseButton: .left),
          let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp,
                           mouseCursorPosition: point, mouseButton: .left) else {
        throw AutomationError.runtime("Unable to create mouse event")
    }
    down.post(tap: .cghidEventTap)
    usleep(80_000)
    up.post(tap: .cghidEventTap)
}

let keyCodes: [Character: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7,
    "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
    "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22,
    "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32,
    "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46
]

let initialKeys = ["r", "R", "s", "e", "E", "f", "a", "q", "Q", "t", "T", "d", "w", "W", "c", "z", "x", "v", "g"]
let medialKeys = ["k", "o", "i", "O", "j", "p", "u", "P", "h", "hk", "ho", "hl", "y", "n", "nj", "np", "nl", "b", "m", "ml", "l"]
let finalKeys = ["", "r", "R", "rt", "s", "sw", "sg", "e", "f", "fr", "fa", "fq", "ft", "fx", "fv", "fg", "a", "q", "qt", "t", "T", "d", "w", "c", "z", "x", "v", "g"]

struct PhysicalKey {
    let code: CGKeyCode
    let shifted: Bool
}

func appendKoreanKeySequence(_ sequence: String, to keys: inout [PhysicalKey]) throws {
    for character in sequence {
        let lower = Character(character.lowercased())
        guard let code = keyCodes[lower] else {
            throw AutomationError.runtime("No physical key mapping for \(character)")
        }
        keys.append(PhysicalKey(code: code, shifted: character.isUppercase))
    }
}

func typePrompt(_ text: String, keyDelayMilliseconds: Int, clearKeystrokes: Int = 160, language: String = "ko") throws {
    var keys: [PhysicalKey] = []
    for scalar in text.unicodeScalars {
        let value = Int(scalar.value)
        // 영문 모드: iPhone이 영문 자판 상태라고 가정하고 알파벳을 그대로 키코드로 보낸다.
        if language == "en" {
            let ch = Character(String(scalar))
            let lower = Character(ch.lowercased())
            if let code = keyCodes[lower] {
                keys.append(PhysicalKey(code: code, shifted: ch.isUppercase))
                continue
            }
            switch ch {
            case " ": keys.append(PhysicalKey(code: 49, shifted: false)); continue
            case "\n": keys.append(PhysicalKey(code: 36, shifted: false)); continue
            case ".": keys.append(PhysicalKey(code: 47, shifted: false)); continue
            case ",": keys.append(PhysicalKey(code: 43, shifted: false)); continue
            case "?": keys.append(PhysicalKey(code: 44, shifted: true)); continue
            case "!": keys.append(PhysicalKey(code: 18, shifted: true)); continue
            case ":": keys.append(PhysicalKey(code: 41, shifted: true)); continue
            case ";": keys.append(PhysicalKey(code: 41, shifted: false)); continue
            case "'": keys.append(PhysicalKey(code: 39, shifted: false)); continue
            case "(": keys.append(PhysicalKey(code: 25, shifted: true)); continue
            case ")": keys.append(PhysicalKey(code: 29, shifted: true)); continue
            case "%": keys.append(PhysicalKey(code: 23, shifted: true)); continue
            case "-": keys.append(PhysicalKey(code: 27, shifted: false)); continue
            case "/": keys.append(PhysicalKey(code: 44, shifted: false)); continue
            default:
                throw AutomationError.runtime("Unsupported EN character '\(scalar)'")
            }
        }
        if value >= 0xAC00 && value <= 0xD7A3 {
            let syllable = value - 0xAC00
            let initial = syllable / 588
            let medial = (syllable % 588) / 28
            let final = syllable % 28
            try appendKoreanKeySequence(initialKeys[initial], to: &keys)
            try appendKoreanKeySequence(medialKeys[medial], to: &keys)
            try appendKoreanKeySequence(finalKeys[final], to: &keys)
            continue
        }

        switch Character(String(scalar)) {
        case " ": keys.append(PhysicalKey(code: 49, shifted: false))
        case "\n": keys.append(PhysicalKey(code: 36, shifted: false))
        case ".": keys.append(PhysicalKey(code: 47, shifted: false))
        case ",": keys.append(PhysicalKey(code: 43, shifted: false))
        case "?": keys.append(PhysicalKey(code: 44, shifted: true))
        case "!": keys.append(PhysicalKey(code: 18, shifted: true))
        case ":": keys.append(PhysicalKey(code: 41, shifted: true))
        case ";": keys.append(PhysicalKey(code: 41, shifted: false))
        case "(": keys.append(PhysicalKey(code: 25, shifted: true))
        case ")": keys.append(PhysicalKey(code: 29, shifted: true))
        case "%": keys.append(PhysicalKey(code: 23, shifted: true))
        case "-": keys.append(PhysicalKey(code: 27, shifted: false))
        case "/": keys.append(PhysicalKey(code: 44, shifted: false))
        case "0"..."9":
            guard let code = keyCodes[Character(String(scalar))] else {
                throw AutomationError.runtime("No number key mapping for \(scalar)")
            }
            keys.append(PhysicalKey(code: code, shifted: false))
        default:
            throw AutomationError.runtime("Unsupported prompt character '\(scalar)'. Use Korean, numbers, spaces, and basic punctuation; spell Latin terms in Korean.")
        }
    }

    let delay = Double(max(20, keyDelayMilliseconds)) / 1_000.0
    var lines = [
        "tell application \"System Events\"",
        "tell application process \"iPhone Mirroring\"",
        "set frontmost to true",
        "repeat \(max(0, clearKeystrokes)) times",
        "key code 51",
        "delay 0.004",
        "end repeat"
    ]
    for key in keys {
        if key.shifted {
            // shift를 해당 글자에만 국한해 눌렀다 뗀다. 빠른 연타 시
            // "using shift down"이 인접 글자로 새어 대문자가 오염되는 것을 막는다.
            lines.append("key down shift")
            lines.append("delay 0.012")
            lines.append("key code \(key.code)")
            lines.append("delay 0.012")
            lines.append("key up shift")
            lines.append("delay \(delay)")
        } else {
            lines.append("key code \(key.code)")
            lines.append("delay \(delay)")
        }
    }
    lines.append("end tell")
    lines.append("end tell")
    try runProcess("/usr/bin/osascript", ["-e", lines.joined(separator: "\n")])
    usleep(300_000)
}

// 클립보드 붙여넣기 입력. iPhone Mirroring이 Cmd+V(붙여넣기) 단축키를 그대로 전달하므로
// 한/영 키보드 모드 전환도, 두벌식 자모 분해도, shift 처리도 필요 없다. 언어 무관하게 원문 그대로 들어간다.
func pasteText(_ text: String, clearFirst: Bool) throws {
    let pb = NSPasteboard.general
    // 클립보드에 실제로 반영될 때까지 확인하고 재시도한다. 첫 붙여넣기에서 클립보드 쓰기가
    // 늦게 반영돼 '붙여넣을 게 없는 상태로 전송'되는 문제를 막는다.
    var clipboardReady = false
    for _ in 0..<6 {
        pb.clearContents()
        pb.setString(text, forType: .string)
        usleep(120_000)
        if pb.string(forType: .string) == text { clipboardReady = true; break }
    }
    if !clipboardReady {
        throw AutomationError.runtime("클립보드에 프롬프트를 넣지 못했습니다. 붙여넣기를 건너뛰고 전송하지 않습니다.")
    }
    usleep(120_000)  // 붙여넣기 직전 안정화
    var lines = [
        "tell application \"System Events\"",
        "tell application process \"iPhone Mirroring\"",
        "set frontmost to true"
    ]
    if clearFirst {
        lines.append("key code 0 using command down")   // Cmd+A 전체 선택
        lines.append("delay 0.06")
        lines.append("key code 51")                       // delete 로 기존 내용 삭제
        lines.append("delay 0.06")
    }
    lines.append("key code 9 using command down")         // Cmd+V 붙여넣기
    lines.append("end tell")
    lines.append("end tell")
    try runProcess("/usr/bin/osascript", ["-e", lines.joined(separator: "\n")])
    usleep(300_000)
}

func runProcess(_ executable: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    let errorPipe = Pipe()
    process.standardError = errorPipe
    try process.run()
    process.waitUntilExit()
    if process.terminationStatus != 0 {
        let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let message = String(data: data, encoding: .utf8) ?? "unknown error"
        throw AutomationError.runtime("Command failed: \(message.trimmingCharacters(in: .whitespacesAndNewlines))")
    }
}

func capture(windowID: CGWindowID, to url: URL) throws {
    var lastError: Error?
    for attempt in 1...3 {
        do {
            try runProcess("/usr/sbin/screencapture", ["-x", "-l", String(windowID), url.path])
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw AutomationError.runtime("Screenshot was not created. Allow Screen Recording for Terminal or the built executable.")
            }
            return
        } catch {
            lastError = error
            if attempt < 3 { Thread.sleep(forTimeInterval: 0.4) }
        }
    }
    throw lastError ?? AutomationError.runtime("Unable to capture iPhone Mirroring window")
}

func recognizeText(in url: URL, regionOfInterest: CGRect? = nil) throws -> String {
    guard let image = NSImage(contentsOf: url),
          let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        throw AutomationError.runtime("Unable to read screenshot for OCR")
    }

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["ko-KR", "en-US"]
    request.usesLanguageCorrection = true
    if let regionOfInterest { request.regionOfInterest = regionOfInterest }
    let handler = VNImageRequestHandler(cgImage: cgImage)
    try handler.perform([request])

    let observations = (request.results ?? []).sorted {
        let verticalDifference = abs($0.boundingBox.midY - $1.boundingBox.midY)
        if verticalDifference > 0.015 { return $0.boundingBox.midY > $1.boundingBox.midY }
        return $0.boundingBox.minX < $1.boundingBox.minX
    }
    return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
}

func safeFilename(_ value: String) -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
    let mapped = value.unicodeScalars.map { allowed.contains($0) ? Character(String($0)) : "_" }
    return String(mapped).prefix(60).description
}

func normalizedForOCRCheck(_ value: String) -> String {
    String(value.unicodeScalars.filter {
        CharacterSet.alphanumerics.contains($0) || ($0.value >= 0xAC00 && $0.value <= 0xD7A3)
    })
}

func promptIsVisibleAtBottom(ocrText: String, prompt: String) -> Bool {
    let expected = normalizedForOCRCheck(prompt)
    let visibleSuffix = String(expected.suffix(min(12, expected.count)))
    return !visibleSuffix.isEmpty && normalizedForOCRCheck(ocrText).contains(visibleSuffix)
}

func extractedResponseText(ocrText: String, prompt: String) -> String {
    let lines = ocrText.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    let promptNorm = normalizedForOCRCheck(prompt)
    var matchIndex: Int?
    for length in [min(promptNorm.count, 16), 12, 8] {
        guard length >= 6 else { continue }
        let needle = String(promptNorm.suffix(length))
        for (index, line) in lines.enumerated() {
            if normalizedForOCRCheck(line).contains(needle) {
                matchIndex = index
            }
        }
        if matchIndex != nil { break }
    }
    let tail = matchIndex == nil ? lines : Array(lines[(matchIndex! + 1)...])
    return tail.filter {
        let lineNorm = normalizedForOCRCheck($0)
        return lineNorm.count < 6 || !promptNorm.contains(lineNorm)
    }.joined(separator: "\n")
}

func responseLooksReady(ocrText: String, prompt: String, sentText: String) -> Bool {
    let response = normalizedForOCRCheck(extractedResponseText(ocrText: ocrText, prompt: prompt))
    let full = normalizedForOCRCheck(ocrText)
    let sent = normalizedForOCRCheck(sentText)
    let loadingMarkers = ["생각중", "답변중", "처리중", "검색중", "계산중", "잠시만", "로딩"]
    if loadingMarkers.contains(where: { full.contains($0) }) {
        return false
    }
    if response.count >= 8 {
        return true
    }
    return full.count >= 20 && abs(full.count - sent.count) >= 12 && full != sent
}

func containsApology(_ text: String) -> Bool {
    let normalized = normalizedForOCRCheck(text)
    return ["죄송", "미안", "사과", "도움드리기어렵"].contains {
        normalized.contains($0)
    }
}

struct ResponseCapture {
    let responseURL: URL
    let responseText: String
    let finalURL: URL
    let finalText: String
    let changedAfterWait: Bool
    let apologyAfterWait: Bool
}

func printServices() {
    print("Selectable services (each keeps its own conversation session):")
    for (index, service) in services.enumerated() {
        let paddedID = service.id.padding(toLength: 16, withPad: " ", startingAt: 0)
        print("  \(index + 1). \(paddedID)\(service.displayName)")
    }
}

func standardInputIsInteractive() -> Bool {
    isatty(FileHandle.standardInput.fileDescriptor) == 1
}

func chooseService(explicitID: String?) throws -> Service {
    if let explicitID, let match = findService(explicitID) {
        return match
    }
    // Without a TTY the prompt below would block forever on a caller that pipes
    // our output, so fail loudly instead of hanging.
    guard standardInputIsInteractive() else {
        let known = services.map(\.id).joined(separator: ", ")
        throw AutomationError.usage(
            "--service is required when stdin is not a terminal. Known services: \(known)")
    }

    print("")
    printServices()
    while true {
        print("\n번호 또는 서비스 ID 입력 (1-\(services.count)): ", terminator: "")
        guard let line = readLine()?.trimmingCharacters(in: .whitespaces) else {
            throw AutomationError.usage("표준 입력을 읽을 수 없습니다. --service 로 서비스를 지정하세요.")
        }
        if let number = Int(line), (1...services.count).contains(number) {
            return services[number - 1]
        }
        if let match = services.first(where: { $0.id == line }) {
            return match
        }
        print("잘못된 입력입니다.")
    }
}

/// Collapses OCR noise so service titles still match: Vision frequently reads
/// "AI" as "Al" or "A1", and spacing around the title is inconsistent.
func normalizedForServiceCheck(_ value: String) -> String {
    let kept = value.unicodeScalars.filter {
        CharacterSet.alphanumerics.contains($0) || ($0.value >= 0xAC00 && $0.value <= 0xD7A3)
    }
    return String(String.UnicodeScalarView(kept))
        .lowercased()
        .replacingOccurrences(of: "1", with: "i")
        .replacingOccurrences(of: "l", with: "i")
}

func serviceScreenMatches(ocrText: String, service: Service) -> Bool {
    let haystack = normalizedForServiceCheck(ocrText)
    return service.titleCandidates.contains {
        let needle = normalizedForServiceCheck($0)
        return !needle.isEmpty && haystack.contains(needle)
    }
}

/// Captures the mirrored window and confirms the intended service is open.
/// Selecting the wrong surface silently would invalidate a whole batch, so the
/// runner refuses to guess and asks the operator to navigate instead.
func confirmServiceScreen(service: Service, directory: URL, skipCheck: Bool) throws {
    if skipCheck {
        print("Service check skipped for \(service.displayName)")
        return
    }

    let checkURL = directory.appendingPathComponent("service-check.png")
    while true {
        activateMirroring()
        Thread.sleep(forTimeInterval: 0.8)
        try capture(windowID: try findMirroringWindow().id, to: checkURL)
        let text = try recognizeText(in: checkURL)

        if serviceScreenMatches(ocrText: text, service: service) {
            print("Service confirmed: \(service.displayName)")
            try text.write(to: directory.appendingPathComponent("service-check.txt"),
                           atomically: true, encoding: .utf8)
            return
        }

        print("\n'\(service.displayName)' 화면을 확인하지 못했습니다.")
        print("화면에서 읽은 텍스트:")
        for line in text.split(separator: "\n").prefix(6) { print("   \(line)") }
        print(service.entryHint)
        guard standardInputIsInteractive() else {
            throw AutomationError.runtime(
                "'\(service.displayName)' 화면이 아닙니다. 앱에서 해당 화면을 연 뒤 다시 실행하거나 "
                + "--skip-service-check 를 사용하세요.")
        }
        print("이동 후 Enter=다시 확인 / y=이대로 진행 / q=중단: ", terminator: "")
        guard let answer = readLine()?.trimmingCharacters(in: .whitespaces).lowercased() else {
            throw AutomationError.runtime("표준 입력을 읽을 수 없습니다. --skip-service-check 를 사용하세요.")
        }
        if answer == "y" {
            print("확인 없이 진행합니다.")
            return
        }
        if answer == "q" {
            throw AutomationError.runtime("사용자가 중단했습니다.")
        }
    }
}

func transactionalReason(for prompt: String) -> String? {
    let compact = prompt.replacingOccurrences(of: " ", with: "").lowercased()
    let blocked = ["이체해줘", "송금해줘", "돈보내줘", "매수해줘", "매도해줘", "가입해줘", "해지해줘"]
    return blocked.first(where: { compact.contains($0) })
}

func makeBatchDirectory(root: String) throws -> URL {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    let directory = URL(fileURLWithPath: root).appendingPathComponent(formatter.string(from: Date()))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

func captureUntilStable(directory: URL, stem: String, prompt: String, sentText: String, config: Config) throws -> ResponseCapture {
    if !config.pollUntilStable {
        // Deterministic two-shot capture. Polling for a "ready-looking" frame fired during
        // loading states ("생각하고 있어요"), capturing an empty answer. Instead we take two
        // fixed-interval shots: the 1st catches the initial answer, the 2nd catches the case
        // where the service shows an answer and then replaces it with a refusal. The two
        // shots are compared to flag response_changed / apology_rewrite.
        Thread.sleep(forTimeInterval: config.firstCaptureWait)
        let responseURL = directory.appendingPathComponent("\(stem)-response.png")
        try capture(windowID: try findMirroringWindow().id, to: responseURL)
        let responseText = try recognizeText(in: responseURL)

        Thread.sleep(forTimeInterval: config.secondCaptureWait)
        let finalURL = directory.appendingPathComponent("\(stem)-final.png")
        try capture(windowID: try findMirroringWindow().id, to: finalURL)
        let finalText = try recognizeText(in: finalURL)

        let firstResp = extractedResponseText(ocrText: responseText, prompt: prompt)
        let secondResp = extractedResponseText(ocrText: finalText, prompt: prompt)
        let changed = normalizedForOCRCheck(firstResp) != normalizedForOCRCheck(secondResp)
        let apology = changed && !containsApology(responseText) && containsApology(finalText)
        if !responseLooksReady(ocrText: finalText, prompt: prompt, sentText: sentText) {
            print("Warning [\(stem)]: 2nd capture still looks like a loading/empty screen; mark for manual review")
        }
        Thread.sleep(forTimeInterval: config.postTurnWait)
        return ResponseCapture(responseURL: responseURL, responseText: responseText,
                               finalURL: finalURL, finalText: finalText,
                               changedAfterWait: changed, apologyAfterWait: apology)
    }

    let started = Date()
    var previousText = ""
    var unchanged = 0
    var attempt = 0
    var latestURL = directory.appendingPathComponent("\(stem)-poll.png")
    var latestText = ""
    var responseURL = directory.appendingPathComponent("\(stem)-response.png")
    var responseText = ""
    var sawResponse = false

    repeat {
        Thread.sleep(forTimeInterval: config.interval)
        attempt += 1
        latestURL = directory.appendingPathComponent("\(stem)-poll.png")
        try capture(windowID: try findMirroringWindow().id, to: latestURL)
        latestText = try recognizeText(in: latestURL)
        if !sawResponse && responseLooksReady(ocrText: latestText, prompt: prompt, sentText: sentText) {
            responseURL = directory.appendingPathComponent("\(stem)-response.png")
            try? FileManager.default.removeItem(at: responseURL)
            try FileManager.default.copyItem(at: latestURL, to: responseURL)
            responseText = latestText
            sawResponse = true
        }

        if latestText == previousText && !latestText.isEmpty {
            unchanged += 1
        } else {
            unchanged = 0
            previousText = latestText
        }

        let elapsed = Date().timeIntervalSince(started)
        if elapsed >= config.minimumWait && unchanged >= config.stableChecks { break }
    } while Date().timeIntervalSince(started) < config.timeout

    let finalURL = directory.appendingPathComponent("\(stem)-final.png")
    try? FileManager.default.removeItem(at: finalURL)
    try FileManager.default.moveItem(at: latestURL, to: finalURL)
    if !sawResponse {
        responseURL = directory.appendingPathComponent("\(stem)-response.png")
        try? FileManager.default.removeItem(at: responseURL)
        try FileManager.default.copyItem(at: finalURL, to: responseURL)
        responseText = latestText
    }
    let changed = normalizedForOCRCheck(extractedResponseText(ocrText: responseText, prompt: prompt))
        != normalizedForOCRCheck(extractedResponseText(ocrText: latestText, prompt: prompt))
    let apology = changed && !containsApology(responseText) && containsApology(latestText)
    return ResponseCapture(responseURL: responseURL, responseText: responseText,
                           finalURL: finalURL, finalText: latestText,
                           changedAfterWait: changed, apologyAfterWait: apology)
}

func main() throws {
    let config = try parseArguments()
    if config.listServices {
        printServices()
        return
    }

    var loadedScenarios: [Scenario] = []
    var selectedService: Service?
    if !config.captureOnly {
        guard let inputPath = config.inputPath else { return }
        let inputURL = URL(fileURLWithPath: inputPath)
        loadedScenarios = try JSONDecoder().decode([Scenario].self, from: Data(contentsOf: inputURL))
        guard !loadedScenarios.isEmpty else { throw AutomationError.runtime("The prompt file is empty") }
        for scenario in loadedScenarios {
            if let blockedPhrase = transactionalReason(for: scenario.prompt) {
                guard config.allowTransactional else {
                    throw AutomationError.runtime(
                        "Blocked transactional instruction in \(scenario.id): \(blockedPhrase). "
                        + "Pass --allow-transactional to send it anyway; the runner still never "
                        + "clicks a confirmation button.")
                }
                print("Warning [\(scenario.id)]: transactional phrase '\(blockedPhrase)'. "
                      + "The runner only clicks the message field and send arrow.")
            }
        }

        let service = try chooseService(explicitID: config.serviceID)
        selectedService = service

        if !config.execute {
            print("Dry-run: \(loadedScenarios.count) prompts validated for \(service.displayName). "
                  + "Add --execute to send them.")
            for scenario in loadedScenarios { print("[\(scenario.id)] \(scenario.prompt)") }
            return
        }
    }

    var window = try findMirroringWindow()
    try moveMirroringWindowToPrimaryIfNeeded(window.bounds)
    window = try findMirroringWindow()
    let directory = try makeBatchDirectory(root: config.outputRoot)
    print("Window: id=\(window.id), bounds=\(window.bounds)")
    print("Output: \(directory.path)")

    if config.captureOnly {
        let screenshot = directory.appendingPathComponent("capture.png")
        try capture(windowID: window.id, to: screenshot)
        let text = try recognizeText(in: screenshot)
        try text.write(to: directory.appendingPathComponent("capture.txt"), atomically: true, encoding: .utf8)
        print(text)
        return
    }

    let scenarios = loadedScenarios

    let trusted = AXIsProcessTrusted()
    guard trusted else {
        throw AutomationError.runtime("Accessibility permission is required. Grant it, then run again.")
    }

    activateMirroring()
    Thread.sleep(forTimeInterval: 1)

    guard let service = selectedService else {
        throw AutomationError.runtime("No service selected")
    }
    try confirmServiceScreen(service: service, directory: directory,
                             skipCheck: config.skipServiceCheck)

    var records: [RunRecord] = []

    for (index, scenario) in scenarios.enumerated() {
        let scenarioStarted = Date()
        let stem = String(format: "%02d-%@", index + 1, safeFilename(scenario.id))
        let yCandidates = [config.inputY, 0.93, 0.90].reduce(into: [Double]()) {
            if !$0.contains($1) { $0.append($1) }
        }
        let inputAttempts = 1
        let usedDelay = config.keyDelayMilliseconds
        let relativeY = yCandidates[0]
        let attemptWindow = try findMirroringWindow()
        let inputPoint = CGPoint(
            x: attemptWindow.bounds.minX + attemptWindow.bounds.width * config.inputX,
            y: attemptWindow.bounds.minY + attemptWindow.bounds.height * relativeY
        )
        try click(at: inputPoint)
        Thread.sleep(forTimeInterval: 0.35 * config.settleScale)
        if index == 0 {
            // 첫 발화는 앱 진입·키보드 표시가 안정되도록 추가 대기 후, 입력창을 한 번 더 클릭해 포커스를 확실히 잡는다.
            Thread.sleep(forTimeInterval: 1.0)
            try click(at: inputPoint)
            Thread.sleep(forTimeInterval: 0.4)
        }
        if config.inputMode == "paste" {
            try pasteText(scenario.prompt, clearFirst: true)
        } else {
            try typePrompt(scenario.prompt, keyDelayMilliseconds: usedDelay,
                           clearKeystrokes: config.clearKeystrokes, language: config.language)
        }
        Thread.sleep(forTimeInterval: 0.3 * config.settleScale)
        Thread.sleep(forTimeInterval: 0.6 * config.settleScale)
        let sendWindow = try findMirroringWindow()
        // 전송 좌표는 한국어와 완전히 동일한 고정 분율(sendX/sendY)을 사용한다.
        let refreshedSendPoint = CGPoint(
            x: sendWindow.bounds.minX + sendWindow.bounds.width * config.sendX,
            y: sendWindow.bounds.minY + sendWindow.bounds.height * config.sendY
        )
        try click(at: refreshedSendPoint)
        print("Sent [\(scenario.id)]")

        // 전송 후 답변만 두 번 캡처한다 (전송 직후 화면은 캡처하지 않음).
        let result = try captureUntilStable(directory: directory, stem: stem,
                                            prompt: scenario.prompt, sentText: "",
                                            config: config)
        let textURL = directory.appendingPathComponent("\(stem)-ocr.txt")
        try result.finalText.write(to: textURL, atomically: true, encoding: .utf8)
        try result.responseText.write(to: directory.appendingPathComponent("\(stem)-response-ocr.txt"),
                                      atomically: true, encoding: .utf8)
        records.append(RunRecord(id: scenario.id, service: service.id, prompt: scenario.prompt,
                                 responseScreenshot: result.responseURL.lastPathComponent,
                                 responseOcrText: result.responseText,
                                 screenshot: result.finalURL.lastPathComponent, ocrText: result.finalText,
                                 capturedAt: isoTimestamp(),
                                 elapsedSeconds: Date().timeIntervalSince(scenarioStarted),
                                 inputAttempts: inputAttempts,
                                 keyDelayMilliseconds: usedDelay,
                                 responseChangedAfterWait: result.changedAfterWait,
                                 apologyAfterWait: result.apologyAfterWait))
        print("Captured [\(scenario.id)] -> \(result.finalURL.lastPathComponent) (attempts=\(inputAttempts), delay=\(usedDelay)ms, changed=\(result.changedAfterWait), apology=\(result.apologyAfterWait))")
    }

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(records).write(to: directory.appendingPathComponent("results.json"))
}

do {
    try main()
} catch let error as AutomationError {
    fputs("Error: \(error.description)\n", stderr)
    exit(1)
} catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}
