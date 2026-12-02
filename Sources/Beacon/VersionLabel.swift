// The version line every build shows in its Settings, App Store included,
// so anyone reporting a problem can say which version they are on.

import SwiftUI
import BeaconCore

/// "Version 1.4 (212)", read from the app's own bundle. Selectable, so it
/// can be copied into a message.
public struct BeaconVersionLabel: View {
    let line: String

    public init(bundle: Bundle = .main) {
        line = AppIdentity.mainBundle(bundle).versionLine
    }

    public var body: some View {
        Text(line)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
    }
}
