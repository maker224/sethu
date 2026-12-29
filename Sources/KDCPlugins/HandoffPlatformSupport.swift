import AppKit
import CoreServices
import Foundation
import ImageIO
import Vision

// MARK: - On-device OCR (macOS Vision)

public enum HandoffOCR {
    public struct Line: Equatable, Sendable {
        public let text: String
        public let confidence: Float

        public init(text: String, confidence: Float) {
            self.text = text
            self.confidence = confidence
        }
    }

    /// Deterministic OCR result assembly used by tests and the Vision callback.
    public static func collate(_ lines: [Line], minimumConfidence: Float = 0.25) -> String? {
        let cleaned = lines
            .filter { $0.confidence >= minimumConfidence }
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return nil }
        return cleaned.joined(separator: "\n")
    }

    /// Runs Apple's on-device Vision text recognizer on an image file.
    public static func recognizeText(in imageURL: URL) async -> String? {
        let path = imageURL.path
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return await Task.detached(priority: .utility) { () -> String? in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(url: URL(fileURLWithPath: path), options: [:])
            do {
                try handler.perform([request])
            } catch {
                return nil
            }
            let lines: [Line] = (request.results ?? []).compactMap { observation in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                return Line(text: candidate.string, confidence: candidate.confidence)
            }
            return collate(lines)
        }.value
    }
}

// MARK: - Downsampled thumbnail cache (keeps menu-bar inbox responsive)

public final class HandoffThumbnailCache: @unchecked Sendable {
    public static let shared = HandoffThumbnailCache()

    private let cache = NSCache<NSString, NSImage>()
    private let lock = NSLock()

    public init(countLimit: Int = 96) {
        cache.countLimit = max(1, countLimit)
    }

    /// Returns a cached downsampled thumbnail, decoding only a bounded-size
    /// thumbnail (never a full-resolution image) for the menu-bar inbox.
    public func thumbnail(for url: URL, maxPixelSize: CGFloat = 120) -> NSImage? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let modified = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let key = "\(url.standardizedFileURL.path)|\(modified)|\(size)|\(Int(maxPixelSize))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = Self.downsample(url: url, maxPixelSize: maxPixelSize) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    public func removeAll() {
        cache.removeAllObjects()
    }

    public static func downsample(url: URL, maxPixelSize: CGFloat) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize),
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}

// MARK: - Screenshot directory / FSEvents filtering

public enum HandoffScreenshotDirectory {
    /// Honors a custom `com.apple.screencapture location` default, otherwise Desktop.
    public static func defaultURL() -> URL {
        if let raw = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
           !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let expanded = (raw as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded, isDirectory: true)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Desktop", isDirectory: true)
    }
}

public enum HandoffScreenshotFilter {
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "webp"
    ]
    private static let screenshotKeywords = [
        // English + common capture tools
        "screenshot", "screen shot", "screencapture", "screen capture", "cleanshot",
        // macOS localized default screenshot names
        "bildschirmfoto", "capture d'écran", "capture d'ecran", "captura de pantalla",
        "captura de tela", "captura de ecrã", "schermata", "schermafbeelding",
        "skärmavbild", "skjermbilde", "skærmbillede", "näyttökuva", "zrzut ekranu",
        "snímek obrazovky", "snímka obrazovky", "снимок экрана", "знімок екрана",
        "ekran resmi", "ekran görüntüsü", "لقطة الشاشة", "لقطة شاشة", "צילום מסך",
        "スクリーンショット", "截屏", "截图", "屏幕快照", "螢幕擷取畫面", "螢幕截圖",
        "스크린샷", "ภาพหน้าจอ", "ảnh chụp màn hình", "tangkapan layar", "स्क्रीनशॉट",
        "στιγμιότυπο οθόνης", "képernyőkép", "captură de ecran", "екранна снимка",
        "snimka zaslona"
    ]

    public static func isImageFilename(_ filename: String) -> Bool {
        let ext = (filename as NSString).pathExtension.lowercased()
        return imageExtensions.contains(ext)
    }

    public static func isScreenshotFilename(_ filename: String) -> Bool {
        let lower = filename.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{02BC}", with: "'")
        guard isImageFilename(lower) else { return false }
        return screenshotKeywords.contains { lower.contains($0) }
    }

    public static func isScreenshotFile(_ url: URL) -> Bool {
        isScreenshotFilename(url.lastPathComponent)
    }

    /// Filters newly-created regular screenshot image files, deduplicated by path.
    public static func filterScreenshotURLs(
        _ urls: [URL],
        fileManager: FileManager = .default
    ) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in urls {
            let standardized = url.standardizedFileURL
            guard seen.insert(standardized.path).inserted else { continue }
            guard isScreenshotFile(standardized) else { continue }
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: standardized.path, isDirectory: &isDir),
                  !isDir.boolValue else { continue }
            result.append(standardized)
        }
        return result
    }

    /// Filters out files that were already known before the watcher started.
    public static func filterNewScreenshots(
        _ urls: [URL],
        knownPaths: Set<String>,
        fileManager: FileManager = .default
    ) -> [URL] {
        let fresh = urls.filter { !knownPaths.contains($0.standardizedFileURL.path) }
        return filterScreenshotURLs(fresh, fileManager: fileManager)
    }
}

/// Watches the macOS screenshot directory via FSEvents (file-level events) and
/// reports newly created screenshot images. Opt-in through Settings.
public final class HandoffScreenshotWatcher: @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.maker224.sethu.handoff.fsevents", qos: .userInteractive)
    private let fileManager: FileManager
    private let onScreenshot: @Sendable (URL) -> Void
    private var stream: FSEventStreamRef?
    private var knownPaths: Set<String> = []
    private var watchingDirectory: URL?

    public init(
        fileManager: FileManager = .default,
        onScreenshot: @escaping @Sendable (URL) -> Void
    ) {
        self.fileManager = fileManager
        self.onScreenshot = onScreenshot
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.withLock { stream != nil }
    }

    public var directory: URL? {
        lock.withLock { watchingDirectory }
    }

    @discardableResult
    public func start(directory: URL = HandoffScreenshotDirectory.defaultURL()) -> Bool {
        stop()
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            return false
        }
        let existing = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        let existingPaths = Set(existing.map {
            directory.appendingPathComponent($0).standardizedFileURL.path
        })
        lock.withLock {
            knownPaths = existingPaths
            watchingDirectory = directory
        }
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagNoDefer
        )
        let paths = [directory.path] as CFArray
        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            handoffFSEventCallback,
            &context,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.35,
            flags
        ) else {
            lock.withLock { watchingDirectory = nil }
            return false
        }
        FSEventStreamSetDispatchQueue(created, queue)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            lock.withLock { watchingDirectory = nil }
            return false
        }
        lock.withLock { stream = created }
        return true
    }

    public func stop() {
        let active = lock.withLock { () -> FSEventStreamRef? in
            let current = stream
            stream = nil
            watchingDirectory = nil
            knownPaths.removeAll()
            return current
        }
        guard let active else { return }
        FSEventStreamStop(active)
        FSEventStreamInvalidate(active)
        FSEventStreamRelease(active)
    }

    fileprivate func handle(paths: [String]) {
        var candidates: [URL] = []
        for path in paths {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: path, isDirectory: &isDir) else { continue }
            let url = URL(fileURLWithPath: path)
            if isDir.boolValue {
                if let children = try? fileManager.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) {
                    candidates.append(contentsOf: children)
                }
            } else {
                candidates.append(url)
            }
        }
        let fresh = lock.withLock { () -> [URL] in
            var result: [URL] = []
            for url in candidates {
                let standardized = url.standardizedFileURL
                if knownPaths.insert(standardized.path).inserted {
                    result.append(standardized)
                }
            }
            return result
        }
        let screenshots = HandoffScreenshotFilter.filterScreenshotURLs(fresh, fileManager: fileManager)
        for url in screenshots {
            onScreenshot(url)
        }
    }
}

private func handoffFSEventCallback(
    _ streamRef: ConstFSEventStreamRef,
    _ clientCallBackInfo: UnsafeMutableRawPointer?,
    _ numEvents: Int,
    _ eventPaths: UnsafeMutableRawPointer,
    _ eventFlags: UnsafePointer<FSEventStreamEventFlags>,
    _ eventIds: UnsafePointer<FSEventStreamEventId>
) {
    guard let clientCallBackInfo else { return }
    let watcher = Unmanaged<HandoffScreenshotWatcher>
        .fromOpaque(clientCallBackInfo)
        .takeUnretainedValue()
    let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
    watcher.handle(paths: paths)
}

// MARK: - Send to Flowlist exporter

public struct HandoffFlowlistConfiguration: Equatable, Sendable {
    public static let defaultCLIPath = "/Applications/Flowlist.app/Contents/MacOS/flowlist"

    /// Optional URL scheme template; `{text}` is replaced with URL-encoded item text.
    public var urlTemplate: String?
    /// Optional local CLI executable (defaults to the installed Flowlist CLI).
    public var cliPath: String?
    /// Optional local JSONL hook file for external automation.
    public var hookFilePath: String?

    public init(urlTemplate: String? = nil, cliPath: String? = nil, hookFilePath: String? = nil) {
        self.urlTemplate = urlTemplate
        self.cliPath = cliPath
        self.hookFilePath = hookFilePath
    }
}

public enum HandoffFlowlistResult: Equatable, Sendable {
    case openedURL(URL)
    case ranCLI
    case wroteHook(URL)
    case copiedClipboard
    case failed(String)
}

public struct HandoffFlowlistExporter: Sendable {
    public typealias URLHandler = @Sendable (URL) -> Bool
    public typealias ClipboardWriter = @Sendable (String) -> Void
    public typealias ProcessRunner = @Sendable (String, [String], String) -> Bool

    private let configuration: HandoffFlowlistConfiguration
    private let openURL: URLHandler
    private let writeClipboard: ClipboardWriter
    private let runProcess: ProcessRunner

    public init(
        configuration: HandoffFlowlistConfiguration = HandoffFlowlistConfiguration(),
        openURL: @escaping URLHandler = { NSWorkspace.shared.open($0) },
        writeClipboard: @escaping ClipboardWriter = { text in
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        },
        runProcess: @escaping ProcessRunner = HandoffFlowlistExporter.defaultProcessRunner
    ) {
        self.configuration = configuration
        self.openURL = openURL
        self.writeClipboard = writeClipboard
        self.runProcess = runProcess
    }

    public static func taskText(for item: HandoffItem) -> String? {
        item.copyableText
    }

    public static func clipboardTask(for item: HandoffItem) -> String? {
        guard let text = taskText(for: item) else { return nil }
        return "Handoff: \(text)"
    }

    public static func url(for item: HandoffItem, template: String) -> URL? {
        guard let text = taskText(for: item) else { return nil }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?#+%")
        let encoded = text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
        let replaced = template.contains("{text}")
            ? template.replacingOccurrences(of: "{text}", with: encoded)
            : template + encoded
        return URL(string: replaced)
    }

    public func send(item: HandoffItem) -> HandoffFlowlistResult {
        guard let text = Self.taskText(for: item) else {
            return .failed("This Handoff item has no text or OCR content to send.")
        }
        if let template = configuration.urlTemplate?.trimmingCharacters(in: .whitespacesAndNewlines),
           !template.isEmpty,
           let url = Self.url(for: item, template: template),
           openURL(url) {
            return .openedURL(url)
        }
        let configuredCLI = configuration.cliPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cliPath = configuredCLI.isEmpty ? HandoffFlowlistConfiguration.defaultCLIPath : configuredCLI
        if FileManager.default.isExecutableFile(atPath: cliPath),
           runProcess(cliPath, ["add", "--stdin"], text) {
            return .ranCLI
        }
        if let hook = configuration.hookFilePath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !hook.isEmpty {
            let expanded = (hook as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded)
            do {
                try appendHook(text: text, to: url)
                return .wroteHook(url)
            } catch {
                // Fall through to the clipboard-formatted task export.
            }
        }
        let clipboardText = Self.clipboardTask(for: item) ?? text
        writeClipboard(clipboardText)
        return .copiedClipboard
    }

    /// Async variant used by the UI: keeps AppKit URL/clipboard calls on the
    /// main actor while running the blocking CLI/hook work off the main thread.
    public func sendOffMain(item: HandoffItem) async -> HandoffFlowlistResult {
        guard let text = Self.taskText(for: item) else {
            return .failed("This Handoff item has no text or OCR content to send.")
        }
        if let template = configuration.urlTemplate?.trimmingCharacters(in: .whitespacesAndNewlines),
           !template.isEmpty,
           let url = Self.url(for: item, template: template) {
            let opened = await MainActor.run { openURL(url) }
            if opened { return .openedURL(url) }
        }
        let configuredCLI = configuration.cliPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cliPath = configuredCLI.isEmpty ? HandoffFlowlistConfiguration.defaultCLIPath : configuredCLI
        if FileManager.default.isExecutableFile(atPath: cliPath) {
            let runner = runProcess
            let ran = await Task.detached(priority: .userInitiated) {
                runner(cliPath, ["add", "--stdin"], text)
            }.value
            if ran { return .ranCLI }
        }
        if let hook = configuration.hookFilePath?.trimmingCharacters(in: .whitespacesAndNewlines),
           !hook.isEmpty {
            let expanded = (hook as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded)
            let wrote = await Task.detached(priority: .utility) { [self] in
                do {
                    try appendHook(text: text, to: url)
                    return true
                } catch {
                    return false
                }
            }.value
            if wrote { return .wroteHook(url) }
        }
        let clipboardText = Self.clipboardTask(for: item) ?? text
        let writer = writeClipboard
        await MainActor.run { writer(clipboardText) }
        return .copiedClipboard
    }

    private func appendHook(text: String, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entry: [String: JSONValue] = [
            "text": .string(text),
            "source": .string("sethu-handoff"),
            "createdAtMs": .number(Double(Int64((Date().timeIntervalSince1970 * 1000).rounded())))
        ]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(JSONValue.object(entry))
        data.append(0x0A)
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    public static func defaultProcessRunner(executable: String, arguments: [String], stdin: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            if let data = stdin.data(using: .utf8) {
                input.fileHandleForWriting.write(data)
            }
            try? input.fileHandleForWriting.close()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}
