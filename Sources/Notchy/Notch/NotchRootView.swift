import SwiftUI

/// Wurzel-View des Panels: schwarze Form, die zwischen Notch-Größe und 600×300 animiert.
struct NotchRootView: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        let size = model.currentSize
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if model.isExpanded {
                    ExpandedNotchView(model: model)
                        .frame(width: model.expandedSize.width, height: model.expandedSize.height)
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.08)),
                            removal: .opacity.animation(.easeIn(duration: 0.08))
                        ))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .background(Color.black)
            .modifier(NotchClip(hasNotch: model.geometry.hasNotch, expanded: model.isExpanded, height: size.height))
            .shadow(color: .black.opacity(model.isExpanded ? 0.45 : 0), radius: 14, y: 6)
            .padding(.top, model.currentTopInset)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.36, dampingFraction: 0.8), value: model.isExpanded)
    }
}

/// Inhalt im aufgeklappten Zustand: Kopfzeile mit Tabs + aktiver Tab.
struct ExpandedNotchView: View {
    @ObservedObject var model: NotchViewModel
    @AppStorage(Settings.selectedTabKey) private var selectedTabID: String = TabRegistry.all[0].id

    private var selectedTab: NotchTab {
        TabRegistry.all.first { $0.id == selectedTabID } ?? TabRegistry.all[0]
    }

    var body: some View {
        let g = model.geometry
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                // Links der Kamera: Tabs
                HStack(spacing: 2) {
                    ForEach(TabRegistry.all) { tab in
                        HeaderIconButton(systemImage: tab.systemImage,
                                         help: tab.title,
                                         isActive: tab.id == selectedTab.id) {
                            selectedTabID = tab.id
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Color.clear.frame(width: g.notchWidth)

                // Rechts der Kamera: Titel + Aktionen
                HStack(spacing: 2) {
                    Text(selectedTab.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .padding(.trailing, 6)
                    HeaderIconButton(systemImage: model.isPinned ? "pin.fill" : "pin",
                                     help: model.isPinned ? "Lösen" : "Anheften (bleibt offen)",
                                     isActive: model.isPinned) {
                        model.isPinned.toggle()
                    }
                    HeaderIconButton(systemImage: "gearshape", help: "Einstellungen", isActive: false) {
                        SettingsWindowController.shared.show()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: g.headerHeight)

            selectedTab.content()
                .environmentObject(model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, g.hasNotch ? 26 : 14)
        .padding(.top, g.hasNotch ? 0 : 4)
        .padding(.bottom, 12)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

struct HeaderIconButton: View {
    let systemImage: String
    let help: String
    let isActive: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 24)
                .foregroundStyle(isActive ? .white : .white.opacity(0.55))
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.white.opacity(isActive ? 0.16 : (hovering ? 0.08 : 0)))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
    }
}
