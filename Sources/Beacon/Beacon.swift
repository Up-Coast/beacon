// The whole public surface a host app touches.
//
// Adopting Beacon is meant to be three things: configure it once at launch,
// put a button somewhere, and run the indexer in your build. Everything
// else in this package is reachable, but nothing else is required — and
// that constraint is the product. A reporting system people have to
// integrate carefully is a reporting system that doesn't get integrated.

import SwiftUI
import BeaconCore
import BeaconDiagnostics
import BeaconGitHub
import BeaconUI

// One import in the host: the types the configuration call needs — the
// report values, the log, and the transports — all arrive with `Beacon`.
@_exported import BeaconCore
@_exported import BeaconDiagnostics
@_exported import BeaconGitHub

@MainActor
public enum Beacon {

    private static var stored: BeaconConfiguration?

    /// The account reporters sign in to from inside the sheet, on the
    /// GitHub route.
    public private(set) static var gitHubAccount: GitHubAccount?

    /// Call once, at launch, before anything can open the sheet.
    ///
    /// - Parameters:
    ///   - gitHubAccount: pass one when reports go to GitHub as whoever is
    ///     signed in, and the sheet offers GitHub sign-in to anyone who
    ///     isn't yet. Leave it out when the host signs people in itself.
    ///   - audience: who is offered the report button and the walkthrough.
    ///     `.testBuilds` keeps both out of App Store builds.
    public static func configure(_ configuration: BeaconConfiguration,
                                 gitHubAccount: GitHubAccount? = nil,
                                 audience: BeaconAudience = .everyone) {
        stored = configuration
        self.gitHubAccount = gitHubAccount
        BeaconLog.shared.info(
            "Beacon ready for \(configuration.app.name) \(configuration.app.versionAndBuild) "
            + "\u{2014} reports go to "
            + configuration.transport.destinationDescription,
            category: "beacon")
        if let gitHubAccount, !gitHubAccount.canKeepASignIn {
            BeaconLog.shared.warning(
                "this build cannot keep a GitHub sign-in, so nobody can report from it: "
                + GitHubTokenStore.explain(gitHubAccount.keychainStatus),
                category: "beacon")
        }
        ShakeToReport.shared.isEnabled = configuration.opensReportOnShake
        Task {
            await BeaconAvailability.shared.resolve(
                for: audience, developerMenu: configuration.developerMenu)
            if isOffered && configuration.showsFloatingButton {
                FloatingReportButton.shared.show()
            } else {
                FloatingReportButton.shared.hide()
            }
        }
    }

    /// Whether this build offers reporting at all. Views that read it are
    /// redrawn when it's settled, which on `.testBuilds` takes a moment at
    /// launch. False until then, so nothing flashes up in an App Store
    /// build.
    public static var isOffered: Bool {
        isConfigured && BeaconAvailability.shared.isOffered
    }

    /// The live configuration. Reaching this before `configure` is a
    /// programming mistake in the host, and it fails loudly here rather
    /// than showing an empty sheet at the moment somebody needed it.
    public static var configuration: BeaconConfiguration {
        guard let stored else {
            preconditionFailure(
                "Beacon.configure(_:) has not been called. Call it at launch, "
                + "before any view can present the report sheet.")
        }
        return stored
    }

    public static var isConfigured: Bool { stored != nil }

    /// Whether the Developer menu is offered: in a build run from Xcode or
    /// installed straight from the Mac, and in any build while the builder's
    /// own account is signed in (`developerMenu.isOwner`), unless the
    /// configuration's `developerMenu.availability` says otherwise. False
    /// until settled, and views that read it are redrawn when it is.
    public static var isDeveloperMenuOffered: Bool {
        isConfigured && BeaconAvailability.shared.isDeveloperMenuOffered
    }

    /// True once Beacon knows whether the Developer menu is offered: the
    /// build's channel is known and no `developerMenu.isOwner` check is
    /// running. Wait for it before taking anything away on the strength of
    /// `developerEntitlementOverride` being nil (a paywall or a subscription
    /// gate), or the builder's own account sees it for a moment before the
    /// owner check answers. True when Beacon is not configured.
    public static var isDeveloperAccessSettled: Bool {
        !isConfigured || BeaconAvailability.shared.isSettled
    }

    /// Asks the host's `developerMenu.isOwner` again. Call it after a sign-in
    /// or a sign-out, so the menu appears for the builder's own account and
    /// goes when they leave.
    public static func refreshDeveloperMenuOwner() async {
        guard isConfigured else { return }
        await BeaconAvailability.shared.resolveOwner(configuration.developerMenu)
    }

    /// The plan the builder picked in the Developer menu, or the development
    /// default. Nil when the menu is not offered or the builder picked the
    /// real answer.
    public static var developerPlan: DeveloperPlan? {
        guard isDeveloperMenuOffered else { return nil }
        return DeveloperPlanStore().plan(from: configuration.developerMenu.plans)
    }

    /// The entitlements the app should act on instead of its subscription
    /// service's answer, or nil to use the real answer. Always nil when the
    /// Developer menu is not offered.
    public static var developerEntitlementOverride: Set<String>? {
        guard isConfigured else { return nil }
        return DeveloperPlanStore().entitlementOverride(
            plans: configuration.developerMenu.plans, menuOffered: isDeveloperMenuOffered)
    }

    /// Sends `fields` privately: swept for secrets, sealed on this device to
    /// the owner's public key, and stored away from GitHub, where only the
    /// owner can read them. Use it for details the app sends on its own that
    /// must never become an issue. Returns the message's id, which a public
    /// report may cite; pass your own `id` (a UUID) to make a retry land on
    /// the same message instead of a second one.
    ///
    /// Throws `PrivateDelivery.Failure.notEnabled` unless the app turned
    /// private delivery on, and `.notConsented` until the person accepted the
    /// notice that says this happens (when that is what covers it). Nothing
    /// leaves the device in either case.
    @discardableResult
    public static func sendPrivately(_ fields: [String: String],
                                     id: String = UUID().uuidString) async throws -> String {
        let configuration = configuration
        guard let delivery = configuration.privateDelivery else { throw PrivateDelivery.Failure.notEnabled }
        guard let uuid = UUID(uuidString: id) else { throw PrivateDelivery.Failure.invalidID }
        let id = uuid.uuidString.lowercased()
        let noticeVersion = try configuration.privateDeliveryNoticeVersion()
        let details = try delivery.details(
            id: id, fields: fields, app: configuration.app, hostSecrets: configuration.hostSecrets(),
            noticeVersion: noticeVersion)
        let sealed = try PrivateSealing.seal(details, to: delivery.ownerPublicKey)
        try await delivery.send(sealed, id: id, app: configuration.app.bundleIdentifier)
        BeaconLog.shared.info("sent details privately (\(details.fields.count) fields)", category: "beacon")
        return id
    }

    /// The log the host writes to. Its last few hundred lines ride on
    /// every report automatically.
    public nonisolated static var log: BeaconLog { .shared }

    /// Whether this person has been shown the walkthrough.
    public static func hasSeenWalkthrough(
        defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: walkthroughKey)
    }

    public static func markWalkthroughSeen(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: walkthroughKey)
    }

    static let walkthroughKey = "beacon.walkthrough.seen"

    /// Whether reports from this build are the builder's. False until the
    /// build's channel is settled, so nothing is marked by mistake.
    static var isBuilderBuild: Bool {
        guard isConfigured, let channel = BeaconAvailability.shared.channel else { return false }
        return channel.marksReportsFromBuilder(configuration.buildsBuilderReportsImmediately)
    }

    /// The report sheet, as every way in opens it: the button, a shake, the
    /// floating button and the Developer menu.
    static func reportSheet(onClose: (() -> Void)? = nil) -> BeaconSheet {
        BeaconSheet(configuration: configuration, gitHubAccount: gitHubAccount,
                    isBuilderBuild: isBuilderBuild, onClose: onClose)
    }

    /// Clears everything Beacon remembers on this device: the walkthrough
    /// seen, the Developer menu's plan choice, consent and the anonymous
    /// reporter's name. The Developer menu's reset calls it after the host's.
    public static func resetBeaconSettings(defaults: UserDefaults = .standard) {
        BeaconDefaults.removeAll(from: defaults)
    }
}

// MARK: - What a host puts in its views

public extension View {
    /// Present the report flow.
    ///
    ///     .beaconReportSheet(isPresented: $reporting)
    func beaconReportSheet(isPresented: Binding<Bool>) -> some View {
        sheet(isPresented: isPresented) {
            Beacon.reportSheet()
        }
    }

    /// Open a feedback email from your own button.
    ///
    ///     .beaconFeedbackSheet(isPresented: $sendingFeedback)
    ///
    /// The draft is addressed to `feedbackEmailAddress`, with the app named in the subject and one line at
    /// the foot saying which version and device it came from. The person writes and sends it from their
    /// own mail. The host decides where its button goes and who sees it: `audience` does not apply.
    func beaconFeedbackSheet(isPresented: Binding<Bool>) -> some View {
        modifier(FeedbackEmailPresenter(isPresented: isPresented, configuration: Beacon.configuration))
    }

    /// Show the walkthrough card over this view, and remember that it was
    /// shown once it is closed. Put it on the app's root view, so the card
    /// floats over the whole app.
    func beaconWalkthrough(isPresented: Binding<Bool>) -> some View {
        modifier(BeaconWalkthroughOverlay(isPresented: isPresented) {
            let configuration = Beacon.configuration
            return BeaconWalkthrough(
                appName: configuration.app.name,
                wayIn: ReportWayIn(opensOnShake: ShakeToReport.isActive(configuration),
                                   showsFloatingButton: configuration.showsFloatingButton)) {
                Beacon.markWalkthroughSeen()
                isPresented.wrappedValue = false
            }
        })
    }

    @available(*, deprecated, renamed: "beaconWalkthrough(isPresented:)",
               message: "The walkthrough is a card over the app now, not a sheet.")
    func beaconWalkthroughSheet(isPresented: Binding<Bool>) -> some View {
        beaconWalkthrough(isPresented: isPresented)
    }

    /// Show the walkthrough once, the first time this view appears. Put it
    /// on the app's main view and new testers get shown how to report
    /// before they need to.
    func beaconWalkthroughOnFirstRun() -> some View {
        modifier(FirstRunWalkthrough())
    }
}

struct FirstRunWalkthrough: ViewModifier {
    @State private var showing = false

    func body(content: Content) -> some View {
        content
            .beaconWalkthrough(isPresented: $showing)
            // Keyed on availability, so a test build that settles after
            // this view appears still shows the walkthrough once.
            .task(id: Beacon.isOffered) {
                guard Beacon.isOffered, !Beacon.hasSeenWalkthrough() else { return }
                showing = true
            }
    }
}

/// A ready-made button, for hosts that just want one somewhere.
public struct BeaconReportButton: View {
    @State private var reporting = false
    var title: String

    public init(title: String = "Report a problem") {
        self.title = title
    }

    public var body: some View {
        if Beacon.isOffered {
            Button {
                reporting = true
            } label: {
                Label { Text(title) } icon: { BeaconMark() }
            }
            .beaconReportSheet(isPresented: $reporting)
        }
    }
}
