import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "Notchy – Einstellungen"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?
    @AppStorage(Settings.hoverDelayKey) private var hoverDelay: Double = 0.1
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section("Allgemein") {
                Toggle("Beim Login starten", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        guard newValue != LoginItem.isEnabled else { return }
                        do {
                            try LoginItem.setEnabled(newValue)
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = LoginItem.isEnabled
                        }
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
                LabeledContent("Verzögerung beim Aufklappen") {
                    HStack {
                        Slider(value: $hoverDelay, in: 0...0.6, step: 0.05)
                            .frame(width: 160)
                        Text(String(format: "%.2f s", hoverDelay))
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            }

            Section("Zwischenablage") {
                LabeledContent("Speicherort") {
                    Text(ClipboardStore.shared.directory.path)
                        .font(.caption)
                        .textSelection(.enabled)
                        .lineLimit(2)
                }
                Button(confirmClear ? "Wirklich alle Einträge löschen?" : "Verlauf löschen", role: .destructive) {
                    if confirmClear {
                        ClipboardStore.shared.clearAll()
                        confirmClear = false
                    } else {
                        confirmClear = true
                    }
                }
            }

            Section {
                LabeledContent("Version") {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
