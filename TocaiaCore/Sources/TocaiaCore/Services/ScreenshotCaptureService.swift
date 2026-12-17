import Foundation
#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
#endif
#if canImport(Vision)
import Vision
#endif
#if canImport(ImageIO)
import ImageIO
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif
import CoreGraphics
import os

public enum ScreenshotCaptureError: Error, Sendable, CustomStringConvertible {
    case unsupportedPlatform
    case noDisplayAvailable
    case screenshotFailed(String)
    case ocrFailed(String)
    case ioFailed(String)

    public var description: String {
        switch self {
        case .unsupportedPlatform:     return "Screenshot capture is only available on macOS."
        case .noDisplayAvailable:      return "No display available for screenshot capture."
        case .screenshotFailed(let m): return "Screenshot failed: \(m)"
        case .ocrFailed(let m):        return "OCR failed: \(m)"
        case .ioFailed(let m):         return "I/O failed: \(m)"
        }
    }
}

public protocol ScreenshotCaptureService: AnyObject, Sendable {
    func capture(for meetingID: Meeting.ID, triggerPhrase: String?) async throws -> MeetingScreenshot
    func discard(_ screenshot: MeetingScreenshot, for meetingID: Meeting.ID) async
}

public extension ScreenshotCaptureService {
    func discard(_ screenshot: MeetingScreenshot, for meetingID: Meeting.ID) async {}
}

#if canImport(ScreenCaptureKit) && canImport(Vision) && canImport(ImageIO)
public final class LiveScreenshotCaptureService: ScreenshotCaptureService {
    private static let log = Logger(subsystem: "app.tocaia.Tocaia", category: "screenshot")
    private static let ocrCharCap = 4_000

    private let rootDirectory: URL

    public init(rootDirectory: URL? = nil) {
        if let root = rootDirectory {
            self.rootDirectory = root
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            self.rootDirectory = home
                .appendingPathComponent(".tocaia", isDirectory: true)
                .appendingPathComponent("screenshots", isDirectory: true)
        }
    }

    public func capture(for meetingID: Meeting.ID, triggerPhrase: String?) async throws -> MeetingScreenshot {
        try Task.checkCancellation()
        let image = try await captureMainDisplay()
        try Task.checkCancellation()
        let capturedAt = Date()
        let ocrText = (try? await recognizeText(in: image)) ?? ""
        try Task.checkCancellation()
        let id = UUID()
        let url = imageURL(for: id, in: meetingID)
        try writePNG(image, to: url)
        return MeetingScreenshot(
            id: id,
            capturedAt: capturedAt,
            triggerPhrase: triggerPhrase,
            ocrText: Self.truncated(ocrText),
            imagePath: url.path
        )
    }

    public func discard(_ screenshot: MeetingScreenshot, for meetingID: Meeting.ID) async {
        let url = imageURL(for: screenshot.id, in: meetingID)
        guard screenshot.imagePath == url.path else { return }
        removeImage(at: url)
    }

    private func imageURL(for id: MeetingScreenshot.ID, in meetingID: Meeting.ID) -> URL {
        rootDirectory.appendingPathComponent(meetingID.uuidString, isDirectory: true)
            .appendingPathComponent("\(id.uuidString).png")
    }

    private func removeImage(at url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            return
        } catch {
            Self.log.error("Unable to remove uncommitted screenshot")
        }
    }

    private func captureMainDisplay() async throws -> CGImage {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.current
        } catch {
            throw ScreenshotCaptureError.screenshotFailed("\(error)")
        }
        try Task.checkCancellation()
        let mainID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainID }) else {
            throw ScreenshotCaptureError.noDisplayAvailable
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.showsCursor = false
        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            throw ScreenshotCaptureError.screenshotFailed("\(error)")
        }
    }

    private func recognizeText(in image: CGImage) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = [.init(identifier: "en-US"), .init(identifier: "pt-BR")]
        let observations = try await request.perform(on: image)
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private func writePNG(_ image: CGImage, to fileURL: URL) throws {
        let dir = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            throw ScreenshotCaptureError.ioFailed("createDirectory: \(error)")
        }
        try Task.checkCancellation()
        var saved = false
        defer { if !saved { removeImage(at: fileURL) } }
        guard let destination = CGImageDestinationCreateWithURL(
            fileURL as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw ScreenshotCaptureError.ioFailed("CGImageDestinationCreateWithURL returned nil")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ScreenshotCaptureError.ioFailed("CGImageDestinationFinalize returned false")
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        try Task.checkCancellation()
        saved = true
    }

    private static func truncated(_ text: String) -> String {
        guard text.count > ocrCharCap else { return text }
        return String(text.prefix(ocrCharCap)) + "…"
    }
}
#endif

public final class StubScreenshotCaptureService: ScreenshotCaptureService {
    public init() {}

    public func capture(for meetingID: Meeting.ID, triggerPhrase: String?) async throws -> MeetingScreenshot {
        MeetingScreenshot(
            id: UUID(),
            capturedAt: .now,
            triggerPhrase: triggerPhrase,
            ocrText: "Stub OCR — visual context captures are disabled in stub mode.",
            imagePath: nil
        )
    }
}

public enum ScreenshotTriggerDetector {
    static let phrases: [String] = [
        // English
        "see my screen", "see this", "see here", "look at this", "look at my screen",
        "this diagram", "this architecture", "this design", "this drawing",
        "on my screen", "sharing my screen", "i'm showing", "im showing",
        // Portuguese
        "vê minha tela", "veja minha tela", "veja a tela",
        "veja isso", "veja aqui", "olha isso", "olha esse", "olha essa",
        "esse diagrama", "essa arquitetura", "esse desenho", "este desenho",
        "compartilhando a tela", "to mostrando", "estou mostrando",
    ]

    private static let patterns = phrases.map { (phrase: $0, words: normalizedWords($0)) }

    public static func match(in text: String) -> String? {
        let words = normalizedWords(text)
        return patterns.first { words.contains($0.words) }?.phrase
    }

    private static func normalizedWords(_ text: String) -> String {
        let words = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }
        return " " + words.joined(separator: " ") + " "
    }
}
