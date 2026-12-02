// Shake to report: on a phone, shaking it opens the report sheet.
//
// A host turns it on with `opensReportOnShake: true`. UIKit hands a shake to
// whoever is first responder and then up the responder chain, which always
// ends at the window. So the window passes it on as a notification, and
// Beacon opens the same sheet the floating button opens. Nothing is
// swizzled: UIWindow's own override only posts and then calls through.
// A Mac has nothing to shake, so none of this is built there.

import SwiftUI
import BeaconCore
#if os(iOS)
import UIKit
#endif

@MainActor
final class ShakeToReport {
    static let shared = ShakeToReport()

    /// Whether this configuration has shake to report on this platform.
    static func isActive(_ configuration: BeaconConfiguration) -> Bool {
        #if os(iOS)
        configuration.opensReportOnShake
        #else
        false
        #endif
    }

    #if os(iOS)
    static let didShake = Notification.Name("beacon.didShake")
    private var observer: NSObjectProtocol?

    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            if isEnabled {
                observer = NotificationCenter.default.addObserver(
                    forName: Self.didShake, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated {
                        guard Beacon.isOffered else { return }
                        FloatingReportButton.shared.openReport()
                    }
                }
            } else if let observer {
                NotificationCenter.default.removeObserver(observer)
                self.observer = nil
            }
        }
    }
    #else
    var isEnabled = false
    #endif
}

#if os(iOS)
extension UIWindow {
    override open func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake {
            NotificationCenter.default.post(name: ShakeToReport.didShake, object: self)
        }
        super.motionEnded(motion, with: event)
    }
}
#endif
