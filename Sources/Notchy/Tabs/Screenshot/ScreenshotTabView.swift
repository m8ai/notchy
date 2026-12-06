import SwiftUI

struct ScreenshotTabView: View {
    @EnvironmentObject private var notch: NotchViewModel
    @ObservedObject private var service = ScreenshotService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !service.hasPermission {
                permissionBanner
            }

            HStack(spacing: 8) {
                CaptureButton(title: "Bereich", subtitle: "Leertaste: Fenster", systemImage: "rectangle.dashed") {
                    service.capture(.region, notch: notch)
                }
                CaptureButton(title: "Fenster", subtitle: "Fenster anklicken", systemImage: "macwindow") {
                    service.capture(.window, notch: notch)
                }
                CaptureButton(title: "Bildschirm", subtitle: "ganzer Bildschirm", systemImage: "display") {
                    service.capture(.screen, notch: notch)
                }
            }
            .disabled(service.isCapturing)

            Text("Zuletzt")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.5))

            if service.recent.isEmpty {
                Text("Noch keine Aufnahmen")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.4))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(service.recent, id: \.self) { url in
                            RecentShot(url: url) {
                                notch.requestCollapse()
                                EditorWindowController.open(url: url)
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
                Spacer(minLength: 0)
            }
        }
        .onAppear {
            service.refreshPermission()
            service.reloadRecent()
        }
    }

    private var permissionBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text("Notchy braucht die Berechtigung „Bildschirmaufnahme“.")
                .font(.system(size: 11))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button("Erlauben") { service.requestPermission() }
            Button("Neu starten") { service.relaunchApp() }
                .help("Nach dem Erlauben muss Notchy neu gestartet werden")
        }
        .controlSize(.small)
        .padding(8)
        .background(Color.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct CaptureButton: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .regular))
                    .frame(height: 24)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(hovering ? 0.14 : 0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct RecentShot: View {
    let url: URL
    let onOpen: () -> Void
    @State private var hovering = false

    var body: some View {
        Group {
            if let image = ScreenshotService.shared.thumbnail(for: url) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo")
            }
        }
        .frame(width: 112, height: 70)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color.white.opacity(hovering ? 0.6 : 0.15), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onOpen)
        .help("Klicken zum Bearbeiten, Rechtsklick für mehr")
        .contextMenu {
            Button("Bearbeiten", action: onOpen)
            Button("Kopieren") { ScreenshotService.shared.copyToPasteboard(url) }
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button("In den Papierkorb") { ScreenshotService.shared.delete(url) }
        }
    }
}
