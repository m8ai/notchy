import AppKit
import SwiftUI

/// Steuert das Notch-Panel: Position, Maus-Erkennung, Auf-/Zuklappen.
///
/// Das Panel hat eine feste Größe (aufgeklappt + Schatten). Zugeklappt ignoriert es
/// Mausereignisse, damit die Menüleiste darunter bedienbar bleibt. Die Maus wird über
/// globale/lokale Event-Monitore verfolgt (benötigt keine Bedienungshilfen-Berechtigung)
/// und im aufgeklappten Zustand zusätzlich per Timer abgefragt.
@MainActor
final class NotchController {
    let model: NotchViewModel
    private let panel: NotchPanel
    private var monitors: [Any] = []
    private var openTask: DispatchWorkItem?
    private var closeTask: DispatchWorkItem?
    private var pollTimer: Timer?
    private var dragTimer: Timer?
    /// Stand des Drag-Pasteboards beim letzten Mausklick – ändert er sich danach, läuft ein neues Ziehen.
    private var dragBaseline = NSPasteboard(name: .drag).changeCount
    private var screenObserver: NSObjectProtocol?

    private let closeDelay: TimeInterval = 0.25

    init(startPinned: Bool = false) {
        model = NotchViewModel(geometry: NotchGeometry(screen: NotchGeometry.preferredScreen()))
        panel = NotchPanel()

        let host = NSHostingView(rootView: NotchRootView(model: model))
        host.sizingOptions = []
        panel.contentView = host

        model.collapseHandler = { [weak self] in self?.collapse() }
        model.expandHandler = { [weak self] in self?.expand() }

        updatePanelFrame()
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()

        installMonitors()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }

        if startPinned {
            model.isPinned = true
            expand()
        }
    }

    // MARK: Öffnen / Schließen

    func expand() {
        openTask?.cancel()
        openTask = nil
        guard !model.isExpanded else { return }
        switch activeDrag {
        case .files:
            if let tab = TabRegistry.visible.first(where: \.acceptsFileDrops) {
                UserDefaults.standard.set(tab.id, forKey: Settings.selectedTabKey)
            }
        case .linkOrText:
            if let tab = TabRegistry.visible.first(where: \.acceptsLinkDrops) {
                UserDefaults.standard.set(tab.id, forKey: Settings.selectedTabKey)
            }
        case nil:
            break
        }
        model.isExpanded = true
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        startPolling()
    }

    func collapse() {
        closeTask?.cancel()
        closeTask = nil
        guard model.isExpanded else { return }
        model.isExpanded = false
        model.isHeldOpen = false
        panel.ignoresMouseEvents = true
        stopPolling()
        if panel.isKeyWindow {
            // Tastatur-Fokus an die vorherige App zurückgeben
            panel.makeFirstResponder(nil)
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    // MARK: Maus

    private func installMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouse()
                if event.type == .leftMouseDragged { self?.startDragWatch() }
            }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleMouse()
                if event.type == .leftMouseDragged { self?.startDragWatch() }
            }
            return event
        }) {
            monitors.append(local)
        }
        if let down = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                self?.dragBaseline = NSPasteboard(name: .drag).changeCount
                self?.startDragWatch()
            }
        }) {
            monitors.append(down)
        }
    }

    // MARK: Dateien ziehen

    private enum DragKind { case files, linkOrText }

    /// Was gerade gezogen wird: Dateien oder Links/Text (beides → Quick Tools)
    private var activeDrag: DragKind? {
        guard NSEvent.pressedMouseButtons & 1 != 0 else { return nil }
        let pb = NSPasteboard(name: .drag)
        guard pb.changeCount != dragBaseline, let types = pb.types else { return nil }
        // Nur wenn ein eingeschalteter Tab das Gezogene annimmt
        let tabs = TabRegistry.visible
        if types.contains(.fileURL) { return tabs.contains(where: \.acceptsFileDrops) ? .files : nil }
        if types.contains(.URL) || types.contains(.string) {
            return tabs.contains(where: \.acceptsLinkDrops) ? .linkOrText : nil
        }
        return nil
    }

    /// Während eines Drag-Vorgangs liefert macOS nicht immer Maus-Events an globale Monitore.
    /// Deshalb prüft ein leichter Timer, ob gerade eine Datei, ein Link oder Text auf den Notch gezogen wird.
    /// Er läuft nur, solange die linke Maustaste gedrückt ist (Start beim Klicken/Ziehen, Ende beim Loslassen),
    /// damit die App im Leerlauf nicht ständig aufwacht.
    private func startDragWatch() {
        guard dragTimer == nil else { return }
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFileDrag() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
    }

    private func stopDragWatch() {
        dragTimer?.invalidate()
        dragTimer = nil
    }

    private func checkFileDrag() {
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            stopDragWatch()
            return
        }
        guard !model.isExpanded, !model.isHoverSuppressed else { return }
        guard model.collapsedHoverRect.insetBy(dx: -20, dy: -12).contains(NSEvent.mouseLocation),
              activeDrag != nil else { return }
        expand()
    }

    private func startPolling() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleMouse() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func handleMouse() {
        let location = NSEvent.mouseLocation
        if model.isExpanded {
            if model.isPinned || model.isHeldOpen || model.expandedHoverRect.contains(location) {
                closeTask?.cancel()
                closeTask = nil
            } else if closeTask == nil {
                let task = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated { self?.collapse() }
                }
                closeTask = task
                DispatchQueue.main.asyncAfter(deadline: .now() + closeDelay, execute: task)
            }
        } else {
            if !model.isHoverSuppressed && model.collapsedHoverRect.contains(location) {
                guard openTask == nil else { return }
                let task = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated { self?.expand() }
                }
                openTask = task
                DispatchQueue.main.asyncAfter(deadline: .now() + Settings.hoverDelay, execute: task)
            } else {
                openTask?.cancel()
                openTask = nil
            }
        }
    }

    // MARK: Bildschirme

    private func screensChanged() {
        model.geometry = NotchGeometry(screen: NotchGeometry.preferredScreen())
        updatePanelFrame()
    }

    private func updatePanelFrame() {
        let frame = model.geometry.screenFrame
        let size = model.panelSize
        panel.setFrame(NSRect(x: frame.midX - size.width / 2,
                              y: frame.maxY - size.height,
                              width: size.width,
                              height: size.height),
                       display: true)
    }
}
