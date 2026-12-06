import SwiftUI

/// Wurzel-View des Panels: schwarze Form, die zwischen Notch-Größe und 600×300 animiert.
struct NotchRootView: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        let size = model.currentSize
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if !model.isExpanded, let activity = model.activity {
                    CollapsedActivityView(activity: activity, geometry: model.geometry, wing: model.activityWing)
                        .frame(width: size.width, height: size.height)
                        .transition(.opacity)
                }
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
        .animation(.spring(response: 0.36, dampingFraction: 0.8), value: model.activity != nil)
    }
}

/// Inhalt des zugeklappten Notch bei aktiver Live-Anzeige: Symbol links, Text rechts der Kamera.
struct CollapsedActivityView: View {
    let activity: NotchActivity
    let geometry: NotchGeometry
    let wing: CGFloat
    @State private var blink = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: activity.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(activity.tint)
                .frame(width: geometry.hasNotch ? wing - 14 : nil)
            if geometry.hasNotch {
                Spacer(minLength: geometry.notchWidth)
            }
            Text(activity.text)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(activity.tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: geometry.hasNotch ? wing - 10 : nil, alignment: .trailing)
        }
        .padding(.horizontal, geometry.hasNotch ? 6 : 10)
        .opacity(activity.isAlert && blink ? 0.35 : 1)
        .onAppear { startBlinking() }
        .onChange(of: activity.isAlert) { _, _ in startBlinking() }
    }

    private func startBlinking() {
        blink = false
        guard activity.isAlert else { return }
        withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { blink = true }
    }
}

/// Inhalt im aufgeklappten Zustand: Kopfzeile mit Tabs + aktiver Tab.
struct ExpandedNotchView: View {
    @ObservedObject var model: NotchViewModel
    @AppStorage(Settings.selectedTabKey) private var selectedTabID: String = TabRegistry.all[0].id

    private var selectedTab: NotchTab {
        TabRegistry.all.first { $0.id == selectedTabID } ?? TabRegistry.all[0]
    }

    private var horizontalPadding: CGFloat { model.geometry.hasNotch ? 26 : 14 }

    /// Breite eines Tab-Symbols: 28 pt, schmaler (bis 20 pt), wenn links der Kamera sonst kein Platz ist
    private var tabButtonWidth: CGFloat {
        let g = model.geometry
        let side = (model.expandedSize.width - 2 * horizontalPadding - g.notchWidth) / 2
        let count = CGFloat(TabRegistry.all.count)
        let fitting = (side - (count - 1) * Self.tabSpacing) / count
        return max(20, min(28, fitting.rounded(.down)))
    }

    private static let tabSpacing: CGFloat = 1

    var body: some View {
        let g = model.geometry
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                // Links der Kamera: Tabs
                HStack(spacing: Self.tabSpacing) {
                    ForEach(TabRegistry.all) { tab in
                        HeaderIconButton(systemImage: tab.systemImage,
                                         help: tab.title,
                                         isActive: tab.id == selectedTab.id,
                                         width: tabButtonWidth) {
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
        .padding(.horizontal, horizontalPadding)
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
    var width: CGFloat = 28
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .frame(width: width, height: 24)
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
