import SwiftUI

/// Wurzel-View des Panels: schwarze Form, die zwischen Notch-Größe und 600×300 animiert.
struct NotchRootView: View {
    @ObservedObject var model: NotchViewModel

    /// Aufklappen federt leicht nach. Zuklappen läuft etwas ruhiger und ohne Nachfedern aus,
    /// sonst springt die Form pro Bild bis zu 50 pt und wirkt hakelig.
    static let expandAnimation = Animation.spring(response: 0.36, dampingFraction: 0.8)
    static let collapseAnimation = Animation.spring(response: 0.42, dampingFraction: 1)

    var body: some View {
        let size = model.currentSize
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if !model.isExpanded, let activity = model.activity {
                    CollapsedActivityView(activity: activity, geometry: model.geometry, wing: model.activityWing)
                        .frame(width: size.width, height: size.height)
                        // Erst einblenden, wenn die Form fast zu ist
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.18)),
                            removal: .opacity.animation(.easeIn(duration: 0.08))
                        ))
                }
                if model.isExpanded {
                    ExpandedNotchView(model: model)
                        .frame(width: model.expandedSize.width, height: model.expandedSize.height)
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.08)),
                            // Inhalt schrumpft mit der Form mit, statt vom Rand abgeschnitten zu werden
                            removal: .opacity.animation(.easeOut(duration: 0.16))
                                .combined(with: .scale(scale: 0.35, anchor: .top).animation(Self.collapseAnimation))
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
        .animation(model.isExpanded ? Self.expandAnimation : Self.collapseAnimation, value: model.isExpanded)
        .animation(.spring(response: 0.36, dampingFraction: 0.8), value: model.activity != nil)
    }
}

/// Inhalt des zugeklappten Notch bei aktiver Live-Anzeige: Symbol links, Text rechts der Kamera.
/// Beide halten denselben Abstand zum Außenrand, damit nichts an den geschwungenen Ecken klebt.
struct CollapsedActivityView: View {
    let activity: NotchActivity
    let geometry: NotchGeometry
    let wing: CGFloat
    @State private var blink = false

    /// Abstand von Symbol und Text zum Außenrand der Form (die oberen Ecken schwingen 4 pt ein)
    static let outerPadding: CGFloat = 13

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: activity.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(activity.tint)
                .frame(width: geometry.hasNotch ? wing - Self.outerPadding - 5 : nil, alignment: .leading)
            if geometry.hasNotch {
                Spacer(minLength: geometry.notchWidth)
            }
            Text(activity.text)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(activity.tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: geometry.hasNotch ? wing - Self.outerPadding - 5 : nil, alignment: .trailing)
        }
        .padding(.horizontal, geometry.hasNotch ? Self.outerPadding : 12)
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

/// Inhalt im aufgeklappten Zustand: zwei Kopfzeilen + aktiver Tab.
/// Zeile 1 (neben der Kamera): Symbol und Titel des Tabs links, Anheften/Einstellungen rechts.
/// Zeile 2 (unter der Kamera): alle Tabs linksbündig, der aktive als Kapsel mit Namen.
struct ExpandedNotchView: View {
    @ObservedObject var model: NotchViewModel
    @AppStorage(Settings.selectedTabKey) private var selectedTabID: String = TabRegistry.all[0].id
    @AppStorage(Settings.tabOrderKey) private var tabOrder = ""
    @AppStorage(Settings.disabledTabsKey) private var disabledTabs = ""
    @Namespace private var tabNamespace

    private var tabs: [NotchTab] {
        TabRegistry.visible(order: tabOrder, disabled: disabledTabs)
    }

    /// Gewählter Tab; ist er ausgeschaltet, der erste eingeschaltete
    private var selectedTab: NotchTab {
        let tabs = self.tabs
        return tabs.first { $0.id == selectedTabID } ?? tabs[0]
    }

    var body: some View {
        let g = model.geometry
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                // Links der Kamera: aktueller Tab
                HStack(spacing: 8) {
                    Image(systemName: selectedTab.systemImage)
                        .font(.system(size: 13, weight: .semibold))
                    Text(selectedTab.barTitle)
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.leading, 4)
                .frame(maxWidth: .infinity, alignment: .leading)

                Color.clear.frame(width: g.notchWidth)

                // Rechts der Kamera: Aktionen
                HStack(spacing: 2) {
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

            // Unter der Kamera: Tab-Leiste
            // 2 pt Abstand: Mehr passt bei 12 Tabs nicht, wenn „Zwischenablage“ aktiv ist (545 von 548 pt)
            HStack(spacing: 2) {
                ForEach(tabs) { tab in
                    TabBarButton(tab: tab, isActive: tab.id == selectedTab.id, namespace: tabNamespace) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            selectedTabID = tab.id
                        }
                    }
                }
            }
            // Links ausgerichtet: Tabs bleiben an ihrem Platz, der Name des aktiven Tabs schiebt nur nach rechts
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: ExpandedNotchView.tabBarHeight)
            // Etwas Luft zwischen Tab-Leiste und Inhalt (insgesamt 12 pt)
            .padding(.bottom, 6)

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

    static let tabBarHeight: CGFloat = 30
}

/// Tab in der zweiten Kopfzeile: inaktiv nur Symbol, aktiv Kapsel mit Symbol und Namen.
struct TabBarButton: View {
    let tab: NotchTab
    let isActive: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            // Symbol sitzt aktiv wie inaktiv an derselben Stelle (6 pt + 22 pt breit + 6 pt = 34 pt);
            // der Name kommt nur rechts dazu.
            HStack(spacing: 4) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 22)
                if isActive {
                    Text(tab.barTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.trailing, 8)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 6)
            .frame(minHeight: ExpandedNotchView.tabBarHeight)
            .foregroundStyle(isActive ? .white : .white.opacity(hovering ? 0.85 : 0.55))
            .background {
                if isActive {
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                        .matchedGeometryEffect(id: "activeTab", in: namespace)
                } else if hovering {
                    Capsule().fill(Color.white.opacity(0.06))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(tab.title)
        .onHover { hovering = $0 }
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
