// The first-run walkthrough: one card.
//
// The app has its own onboarding, so Beacon says one thing and gets out of
// the way: if you find a problem, here is how to report it. The card floats
// over the app with the app dimmed behind it, and it wears Beacon's own name,
// mark and blue, so it reads as a separate thing on top of the app rather
// than a screen of the app. What is collected and what happens to a report
// are links to the published pages, not more cards. One button closes it.

import SwiftUI
import BeaconCore

/// How a tester opens the report sheet in this app, which is what the card
/// teaches.
public enum ReportWayIn: Sendable, Equatable {
    /// Shaking the phone.
    case shake
    /// Beacon's floating button.
    case floatingButton
    /// The host's own Report a problem button.
    case hostButton

    public init(opensOnShake: Bool, showsFloatingButton: Bool) {
        self = opensOnShake ? .shake : showsFloatingButton ? .floatingButton : .hostButton
    }
}

public struct BeaconWalkthrough: View {
    /// The pages the card links to, published with Beacon's documentation.
    public static let links: [(title: String, url: URL)] = [
        ("What is collected", URL(string: "https://up-coast.github.io/beacon/docs/what-is-collected/")!),
        ("What happens to a report", URL(string: "https://up-coast.github.io/beacon/docs/what-happens-to-a-report/")!),
    ]

    let appName: String
    let wayIn: ReportWayIn
    /// Called when it is closed, so the host can remember not to show it
    /// again.
    let onFinish: () -> Void

    public init(appName: String, wayIn: ReportWayIn, onFinish: @escaping () -> Void = {}) {
        self.appName = appName
        self.wayIn = wayIn
        self.onFinish = onFinish
    }

    /// The card's title and its one sentence.
    var message: (title: String, body: String) {
        switch wayIn {
        case .shake:
            ("Found a problem? Shake your phone.",
             "Hey, if you find a problem in \(appName), shake your phone and report it. "
                + "It takes a minute, and it helps.")
        case .floatingButton:
            ("Found a problem? \(PlatformWording.press) the Beacon button.",
             "Hey, if you find a problem in \(appName), \(PlatformWording.press.lowercased()) "
                + "the Beacon button in the corner of the \(PlatformWording.appSurface) and report it. "
                + "It takes a minute, and it helps.")
        case .hostButton:
            ("Found a problem? Report it.",
             "Hey, if you find a problem in \(appName), \(PlatformWording.press.lowercased()) "
                + "Report a problem and tell us. It takes a minute, and it helps.")
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                BeaconMark().frame(width: 36, height: 36)
                Text("Beacon").font(.headline).foregroundStyle(BeaconMark.blue)
            }
            Text(message.title).font(.title2).bold()
                .fixedSize(horizontal: false, vertical: true)
            Text(message.body).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                ForEach(Self.links, id: \.title) { link in
                    Link(link.title, destination: link.url).font(.footnote)
                }
            }
            .tint(BeaconMark.blue)
            Button {
                onFinish()
            } label: {
                Text("Got it").bold().frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(BeaconMark.blue)
            .keyboardShortcut(.defaultAction)
        }
        .padding(24)
        .frame(maxWidth: 400)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(BeaconMark.blue.opacity(0.35), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 24, y: 8)
        .padding(24)
    }
}

/// Puts the card over the view it is applied to, with that view dimmed
/// behind it. Not a sheet: the app stays in sight.
public struct BeaconWalkthroughOverlay: ViewModifier {
    @Binding var isPresented: Bool
    let walkthrough: () -> BeaconWalkthrough

    public init(isPresented: Binding<Bool>, walkthrough: @escaping () -> BeaconWalkthrough) {
        _isPresented = isPresented
        self.walkthrough = walkthrough
    }

    public func body(content: Content) -> some View {
        content.overlay {
            if isPresented {
                ZStack {
                    Color.black.opacity(0.4).ignoresSafeArea()
                        .accessibilityHidden(true)
                    walkthrough()
                        .accessibilityAddTraits(.isModal)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: isPresented)
    }
}
