import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ConvertTabView: View {
    @ObservedObject private var queue = ConversionQueue.shared
    @AppStorage(ConversionQueue.imageFormatKey) private var imageFormat: ImageFormat = .jpeg
    @AppStorage(ConversionQueue.audioFormatKey) private var audioFormat: AudioFormat = .m4a
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 8) {
            formatBar
            dropArea
        }
    }

    // MARK: Zielformate

    private var formatBar: some View {
        HStack(spacing: 12) {
            FormatMenu(label: "Bilder", systemImage: "photo") {
                ForEach(ImageFormat.allCases) { format in
                    formatButton(format.title, tool: format.requiredTool, selected: imageFormat == format) {
                        imageFormat = format
                    }
                }
            } current: { imageFormat.title }

            FormatMenu(label: "Audio", systemImage: "waveform") {
                ForEach(AudioFormat.allCases) { format in
                    formatButton(format.title, tool: format.requiredTool, selected: audioFormat == format) {
                        audioFormat = format
                    }
                }
            } current: { audioFormat.title }

            HStack(spacing: 4) {
                Image(systemName: "film")
                Text("Video → MP4")
            }
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.6))

            Spacer(minLength: 4)

            if queue.hasFinishedJobs {
                Button("Liste leeren") { withAnimation { queue.clearFinished() } }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    @ViewBuilder
    private func formatButton(_ title: String, tool: ExternalTool?, selected: Bool, action: @escaping () -> Void) -> some View {
        let missing = tool.map { !$0.isAvailable } ?? false
        Button(action: action) {
            if missing, let tool {
                Text("\(title) – braucht \(tool.rawValue) (\(tool.installHint))")
            } else if selected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
        .disabled(missing)
    }

    // MARK: Ablagebereich

    private var dropArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(isTargeted ? 0.12 : 0.04))
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.white.opacity(isTargeted ? 0.7 : 0.18),
                              style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))

            if queue.jobs.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 24))
                    Text("Dateien hierher ziehen")
                        .font(.system(size: 13, weight: .semibold))
                    Text("Bilder, Videos, Audio – auch ganze Ordner")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                    Button("Dateien auswählen …") { chooseFiles() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.top, 2)
                }
                .foregroundStyle(.white.opacity(0.8))
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(queue.jobs) { job in
                            JobRow(job: job)
                        }
                    }
                    .padding(6)
                }
                .scrollIndicators(.never)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            withAnimation { queue.add(files) }
            return true
        } isTargeted: { isTargeted = $0 }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.image, .movie, .audio, .audiovisualContent]
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            queue.add(panel.urls)
        }
    }
}

/// Kompaktes Menü „Bilder: JPG ▾“
private struct FormatMenu<Content: View>: View {
    let label: String
    let systemImage: String
    @ViewBuilder let content: () -> Content
    let current: () -> String

    var body: some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                Text("\(label) → \(current())")
            }
            .font(.system(size: 11, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .help("Zielformat für \(label)")
    }
}

private struct JobRow: View {
    let job: ConversionJob
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: job.kind?.systemImage ?? "questionmark.square.dashed")
                .frame(width: 16)
                .foregroundStyle(.white.opacity(0.6))
            Text(job.input.lastPathComponent)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("→ \(job.targetTitle)")
                .foregroundStyle(.white.opacity(0.45))
                .fixedSize()
            Spacer(minLength: 6)
            status
        }
        .font(.system(size: 11))
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(hovering ? 0.1 : 0.05)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            if case let .done(url) = job.status {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
        .onDrag {
            if case let .done(url) = job.status, let provider = NSItemProvider(contentsOf: url) {
                return provider
            }
            return NSItemProvider()
        }
        .help(helpText)
    }

    @ViewBuilder
    private var status: some View {
        switch job.status {
        case .waiting:
            Text("wartet").foregroundStyle(.white.opacity(0.4))
        case let .running(progress):
            if let progress {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .frame(width: 70)
            } else {
                ProgressView().controlSize(.small).scaleEffect(0.7)
            }
        case .done:
            Label("Fertig", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .lineLimit(1)
                .frame(maxWidth: 230, alignment: .trailing)
        }
    }

    private var helpText: String {
        switch job.status {
        case let .done(url): "Gespeichert als \(url.lastPathComponent) – klicken zeigt sie im Finder, ziehen nimmt die Datei mit"
        case let .failed(message): message
        default: job.input.path
        }
    }
}
