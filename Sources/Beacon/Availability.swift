// Who is offered reporting, and how a build finds out which kind it is.
//
// A report button is for people testing the app. An App Store customer
// can't file into a private repository and shouldn't be shown a
// walkthrough for a tool they can't use, so a host can ask for test builds
// only. Which kind of build this is comes from the App Store's own signed
// record of the install, not from a flag somebody has to remember to flip
// before release.

import Foundation
import StoreKit
import Observation

public enum BeaconAudience: Sendable, Equatable {
    /// Every build offers reporting.
    case everyone
    /// Builds run from Xcode and TestFlight builds do; App Store builds
    /// don't.
    case testBuilds
}

/// Where this copy of the app came from.
public enum DistributionChannel: String, Sendable, Equatable {
    case development
    case testFlight
    case appStore

    /// Read from the App Store's record of this install. When that record
    /// can't be had, a debug build counts as development and anything else
    /// as the App Store: when in doubt, a customer is not shown a tester's
    /// tool.
    public static func current() async -> DistributionChannel {
        // An iOS app installed from the builder's computer (from Xcode, or a Release build put on
        // with devicectl) carries the provisioning profile it was signed with. TestFlight and App
        // Store installs never do. This is read first because the App Store record of a
        // devicectl install is not guaranteed to say "xcode".
        if let provisioned = channel(hasProvisioningProfile: hasEmbeddedProvisioningProfile()) {
            return provisioned
        }
        do {
            let transaction = try await AppTransaction.shared
            return channel(for: transaction.unsafePayloadValue.environment)
        } catch {
            #if DEBUG
            return .development
            #else
            return .appStore
            #endif
        }
    }

    /// `.development` when the app carries a provisioning profile on iOS; nil (ask the App
    /// Store record) otherwise. A Mac app signed for direct distribution carries none.
    static func channel(hasProvisioningProfile: Bool) -> DistributionChannel? {
        #if os(iOS)
        return hasProvisioningProfile ? .development : nil
        #else
        return nil
        #endif
    }

    static func hasEmbeddedProvisioningProfile(bundle: Bundle = .main) -> Bool {
        bundle.path(forResource: "embedded", ofType: "mobileprovision") != nil
    }

    static func channel(for environment: AppStore.Environment) -> DistributionChannel {
        switch environment {
        case .xcode: .development
        case .sandbox: .testFlight
        default: .appStore
        }
    }

    func offers(_ audience: BeaconAudience) -> Bool {
        switch audience {
        case .everyone: true
        case .testBuilds: self != .appStore
        }
    }

    /// The Developer menu is for the builder: a build run from Xcode or
    /// installed straight from the Mac, never TestFlight or the App Store,
    /// unless the host says otherwise.
    /// Whether a report from this build is the builder's: a development
    /// build, the same test the Developer menu uses, with the host's setting
    /// on. Never TestFlight or the App Store.
    func marksReportsFromBuilder(_ buildsImmediately: Bool) -> Bool {
        buildsImmediately && self == .development
    }

    /// `ownerSignedIn` is the host's answer that the signed-in account is
    /// the builder's own: it opens the menu in every build but a `.never` one.
    func offersDeveloperMenu(_ availability: DeveloperMenuAvailability, ownerSignedIn: Bool = false) -> Bool {
        switch availability {
        case .automatic: self == .development || ownerSignedIn
        case .always: true
        case .never: false
        }
    }
}

@MainActor
@Observable
final class BeaconAvailability {
    static let shared = BeaconAvailability()

    private(set) var isOffered = false
    private(set) var isDeveloperMenuOffered = false
    /// Where this copy came from; nil until settled. A report is the
    /// builder's only once this says `.development`.
    private(set) var channel: DistributionChannel?
    /// How many owner checks are running; the answer is unsettled while any is.
    private var ownerChecks = 0
    /// True once the build's channel is known and no owner check is running,
    /// so `isDeveloperMenuOffered` is the final answer for now.
    var isSettled: Bool { channel != nil && ownerChecks == 0 }

    func resolve(for audience: BeaconAudience, developerMenu: DeveloperMenuConfiguration) async {
        let channel = await DistributionChannel.current()
        self.channel = channel
        isOffered = channel.offers(audience)
        isDeveloperMenuOffered = channel.offersDeveloperMenu(developerMenu.availability)
        await resolveOwner(developerMenu)
        Beacon.log.info("this is a \(channel.rawValue) build; reporting is "
                        + (isOffered ? "offered" : "not offered") + "; the Developer menu is "
                        + (isDeveloperMenuOffered ? "offered" : "not offered"), category: "beacon")
    }

    /// Asks the host again whether the builder's own account is signed in,
    /// and offers or withdraws the menu to match. Nothing changes before the
    /// build's channel is known.
    func resolveOwner(_ developerMenu: DeveloperMenuConfiguration) async {
        guard let channel, let isOwner = developerMenu.isOwner else { return }
        ownerChecks += 1
        defer { ownerChecks -= 1 }
        let owner = await isOwner()
        isDeveloperMenuOffered = channel.offersDeveloperMenu(developerMenu.availability, ownerSignedIn: owner)
    }
}
