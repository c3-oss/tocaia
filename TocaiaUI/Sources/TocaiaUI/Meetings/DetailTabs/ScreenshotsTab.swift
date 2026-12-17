import SwiftUI
import AppKit
import TocaiaCore

public struct ScreenshotsTab: View {
    let detail: MeetingDetail

    public init(detail: MeetingDetail) {
        self.detail = detail
    }

    public var body: some View {
        ScrollView {
            if detail.screenshots.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, 80)
            } else {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(detail.screenshots) { shot in
                        screenshotCard(shot)
                    }
                }
                .padding(20)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.dashed")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text("meeting.tab.screenshots.empty.title")
                .font(.callout)
            Text("meeting.tab.screenshots.empty.hint")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func screenshotCard(_ shot: MeetingScreenshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.on.rectangle")
                    .foregroundStyle(.secondary)
                Text(shot.capturedAt, format: .dateTime.hour().minute().second())
                    .font(.callout.monospacedDigit())
                Spacer()
                if let path = shot.imagePath, FileManager.default.fileExists(atPath: path) {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    } label: {
                        Label("meeting.tab.screenshots.reveal", systemImage: "folder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if let phrase = shot.triggerPhrase, !phrase.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("meeting.tab.screenshots.trigger")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\u{201C}\(phrase)\u{201D}")
                        .font(.caption)
                        .italic()
                        .foregroundStyle(.secondary)
                }
            }

            if let path = shot.imagePath,
               let image = loadImage(path: path) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )
            }

            if shot.ocrText.isEmpty {
                Text("meeting.tab.screenshots.no_ocr")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("meeting.tab.screenshots.ocr")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(shot.ocrText)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    )
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func loadImage(path: String) -> NSImage? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return NSImage(contentsOfFile: path)
    }
}
