// The floating report button: a small round button that sits above the
// host's own windows, so a tester can report from wherever they are
// instead of digging through Settings for a menu item.
//
// It is on by default on macOS and off on iOS, where a shake opens the
// sheet; `showsFloatingButton` turns it on or off. Beacon puts it up itself
// once reporting is offered. The host adds nothing to its views for it. Pressing it opens the report sheet in a
// window of its own; the button hides while the sheet is open, so it never
// lands in the sheet's own screenshot.

import SwiftUI
import BeaconCore
import BeaconUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The round button itself, the same on both platforms.
struct FloatingReportBadge: View {
    static let diameter: CGFloat = 44
    var title: String
    var action: () -> Void

    var body: some View {
        BeaconMark()
            .frame(width: Self.diameter, height: Self.diameter)
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text(title))
            .accessibilityAction(.default, action)
            .help(title)
    }
}

@MainActor
final class FloatingReportButton {
    static let shared = FloatingReportButton()
    static let title = "Report a problem"
    static let margin: CGFloat = 24

    /// How far the button rests from the bottom-right corner before anyone drags it: the margin on both
    /// sides, raised by the host's `floatingButtonBottomOffset`.
    static func restingInset(bottomOffset: Double) -> CGSize {
        CGSize(width: margin, height: margin + CGFloat(max(0, bottomOffset)))
    }

    /// The host's bottom offset, or 0 before Beacon is configured.
    static var configuredBottomOffset: Double {
        Beacon.isConfigured ? Beacon.configuration.floatingButtonBottomOffset : 0
    }

    private var isReporting = false

    #if os(macOS)
    private var panel: NSPanel?
    private var reportWindow: NSWindow?
    private var closeObserver: NSObjectProtocol?
    private var windowObservers: [NSObjectProtocol] = []
    /// How far the button sits from the bottom-right corner of the app's window. Dragging the button changes
    /// it; moving or resizing the window keeps it.
    private var inset = FloatingReportButton.restingInset(bottomOffset: FloatingReportButton.configuredBottomOffset)
    private var isPlacing = false

    func show() {
        if panel == nil {
            panel = makePanel()
            observeWindows()
        }
        guard !isReporting else { return }
        place()
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    /// The window the button belongs to: the app's main window, never the button's own or the report's.
    private func hostWindow() -> NSWindow? {
        let candidates = NSApp.windows.filter {
            $0 !== panel && $0 !== reportWindow && $0.isVisible && !$0.isMiniaturized && $0.canBecomeMain
        }
        if let main = NSApp.mainWindow, candidates.contains(main) { return main }
        return candidates.first
    }

    /// Puts the button at its inset from the bottom-right of the host window, or of the screen when the app
    /// has no window yet.
    private func place() {
        guard let panel else { return }
        let size = FloatingReportBadge.diameter
        let area = hostWindow()?.frame ?? NSScreen.main?.visibleFrame
        guard let area else { return }
        isPlacing = true
        panel.setFrameOrigin(NSPoint(x: area.maxX - size - inset.width, y: area.minY + inset.height))
        isPlacing = false
    }

    private func observeWindows() {
        let center = NotificationCenter.default
        let follow: @Sendable (Notification) -> Void = { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self, let window, window !== self.panel else { return }
                self.place()
            }
        }
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification,
                     NSWindow.didBecomeMainNotification, NSWindow.didEndLiveResizeNotification] {
            windowObservers.append(center.addObserver(forName: name, object: nil, queue: .main, using: follow))
        }
        // A drag of the button itself becomes its new inset.
        windowObservers.append(center.addObserver(forName: NSWindow.didMoveNotification, object: panel,
                                                  queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isPlacing, let panel = self.panel,
                      let area = self.hostWindow()?.frame ?? NSScreen.main?.visibleFrame else { return }
                self.inset = CGSize(width: area.maxX - FloatingReportBadge.diameter - panel.frame.origin.x,
                                    height: panel.frame.origin.y - area.minY)
            }
        })
    }

    private func makePanel() -> NSPanel {
        let size = FloatingReportBadge.diameter
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: size, height: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        // Above this app's windows while it is in use; out of the way of
        // every other app's when it isn't.
        panel.hidesOnDeactivate = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView:
            FloatingReportBadge(title: Self.title) { [weak self] in self?.openReport() }
                .gesture(WindowDragGesture()))
        return panel
    }

    private func openReport() {
        guard Beacon.isConfigured, reportWindow == nil else {
            reportWindow?.makeKeyAndOrderFront(nil)
            return
        }
        isReporting = true
        hide()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 660),
                              styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.title = Self.title
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView:
            BeaconSheet(configuration: Beacon.configuration,
                        gitHubAccount: Beacon.gitHubAccount,
                        onClose: { [weak window] in window?.close() }))
        closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                               object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reportClosed() }
        }
        reportWindow = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func reportClosed() {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        reportWindow = nil
        isReporting = false
        show()
    }
    #else
    private var window: UIWindow?
    private var sceneObserver: NSObjectProtocol?
    /// Whether the host wants the button up. The sheet can also be opened by
    /// a shake with the button off, and closing it must not put it up.
    private var isWanted = false

    func show() {
        isWanted = true
        if let window {
            window.isHidden = isReporting
            return
        }
        if attach() { return }
        // At launch the app's scene may not be on screen yet.
        guard sceneObserver == nil else { return }
        sceneObserver = NotificationCenter.default.addObserver(
            forName: UIScene.didActivateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.attach() }
        }
    }

    func hide() {
        isWanted = false
        window?.isHidden = true
    }

    private func attach() -> Bool {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else {
            return window != nil
        }
        let overlay = PassThroughWindow(windowScene: scene)
        overlay.windowLevel = .alert + 1
        let host = UIHostingController(rootView: FloatingOverlay(
            action: { [weak self] in self?.openReport() },
            onFrame: { [weak overlay] in overlay?.buttonFrame = $0 }))
        host.view.backgroundColor = .clear
        overlay.rootViewController = host
        overlay.isHidden = isReporting
        window = overlay
        if let sceneObserver { NotificationCenter.default.removeObserver(sceneObserver) }
        sceneObserver = nil
        return true
    }

    /// Opens the report sheet over whatever is on screen. The button, a
    /// shake and the Developer menu all come here.
    func openReport() {
        guard Beacon.isConfigured, !isReporting,
              let presenter = topViewController() else { return }
        isReporting = true
        window?.isHidden = true
        var sheet: UIViewController?
        let host = UIHostingController(rootView:
            BeaconSheet(configuration: Beacon.configuration,
                        gitHubAccount: Beacon.gitHubAccount,
                        onClose: { [weak self] in
                            sheet?.dismiss(animated: true) { self?.reportClosed() }
                        }))
        sheet = host
        host.presentationController?.delegate = DismissWatcher.shared
        DismissWatcher.shared.onDismiss = { [weak self] in self?.reportClosed() }
        presenter.present(host, animated: true)
    }

    private func reportClosed() {
        isReporting = false
        if isWanted { show() }
    }

    /// The app's own top-most screen, never the overlay.
    private func topViewController() -> UIViewController? {
        let scene = window?.windowScene ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        let appWindow = scene?.windows.first { $0 !== window && $0.isKeyWindow }
            ?? scene?.windows.first { $0 !== window && !$0.isHidden }
        var top = appWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
    #endif
}

#if os(iOS)
/// A window that lets every touch through except on the button. SwiftUI draws the whole overlay in one
/// view, so the window cannot ask the view what is under the finger: the overlay reports where the button
/// is, and only touches inside that rectangle are kept.
private final class PassThroughWindow: UIWindow {
    var buttonFrame: CGRect = .zero

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard buttonFrame.insetBy(dx: -8, dy: -8).contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }
}

/// The button, draggable anywhere on the screen.
private struct FloatingOverlay: View {
    var action: () -> Void
    /// Where the button is, in the window's coordinates, kept current while it is dragged.
    var onFrame: (CGRect) -> Void
    @State private var position: CGPoint?
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            let resting = position ?? CGPoint(
                x: proxy.size.width - FloatingReportBadge.diameter / 2 - FloatingReportButton.margin,
                y: proxy.size.height - FloatingReportBadge.diameter / 2 - FloatingReportButton.margin * 3
                    - CGFloat(FloatingReportButton.configuredBottomOffset))
            FloatingReportBadge(title: FloatingReportButton.title, action: action)
                .background(GeometryReader { badge in
                    Color.clear
                        .onAppear { onFrame(badge.frame(in: .global)) }
                        .onChange(of: badge.frame(in: .global)) { _, frame in onFrame(frame) }
                })
                .position(x: resting.x + drag.width, y: resting.y + drag.height)
                .gesture(DragGesture()
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        position = CGPoint(x: resting.x + value.translation.width,
                                           y: resting.y + value.translation.height)
                    })
        }
        .ignoresSafeArea(.keyboard)
    }
}

/// Brings the button back when the reporter swipes the sheet away.
@MainActor
private final class DismissWatcher: NSObject, UIAdaptivePresentationControllerDelegate {
    static let shared = DismissWatcher()
    var onDismiss: (() -> Void)?

    nonisolated func presentationControllerDidDismiss(_ controller: UIPresentationController) {
        MainActor.assumeIsolated { onDismiss?() }
    }
}
#endif
