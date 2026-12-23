// The Developer menu's values: what the host hands in, and the builder's
// plan choice.
//
// Every app needs the same few tools while it is being built: run onboarding
// again, pretend to be on another plan, see which build and server this is,
// check the server answers, and wipe back to a fresh install. Each app wrote
// its own. They live here instead, so a host wires a few closures and gets
// the same menu as every other app. Nothing in this file knows about
// RevenueCat or any other subscription service: a plan is just the
// entitlement ids it grants.

import Foundation

/// Which builds offer the Developer menu.
public enum DeveloperMenuAvailability: Sendable, Equatable {
    /// Builds run from Xcode or installed straight onto a device from the
    /// Mac. Never TestFlight, never the App Store.
    case automatic
    /// Every build. For a Mac app whose builder builds are Developer ID
    /// signed, which the App Store record cannot tell apart from a
    /// customer's copy. Turn it back to `.automatic` before shipping.
    case always
    /// No build.
    case never
}

/// A plan the builder can pretend to be on.
public struct DeveloperPlan: Sendable, Equatable, Identifiable {
    /// The host's own name for it, stored when the builder picks it.
    public var id: String
    /// What the menu shows ("Free", "Paid").
    public var title: String
    /// The entitlement ids this plan grants. Empty for a free plan.
    public var entitlements: Set<String>
    /// The plan a development install starts on before the builder picks
    /// one. Mark the paid plan, so a build put straight onto a phone is
    /// never paywalled.
    public var isDefaultForDevelopment: Bool

    public init(id: String, title: String, entitlements: Set<String> = [],
                isDefaultForDevelopment: Bool = false) {
        self.id = id
        self.title = title
        self.entitlements = entitlements
        self.isDefaultForDevelopment = isDefaultForDevelopment
    }
}

/// One named check the menu runs when it opens.
public struct DeveloperHealthCheck: Sendable, Identifiable {
    public enum Outcome: Sendable, Equatable {
        /// It worked. The sentence says what was seen.
        case ok(String)
        /// It did not. The sentence says what went wrong.
        case failed(String)
    }

    public var id: String { name }
    /// What is being checked ("Server reachable", "App Check token").
    public var name: String
    public var run: @Sendable () async -> Outcome

    public init(_ name: String, run: @escaping @Sendable () async -> Outcome) {
        self.name = name
        self.run = run
    }
}

/// One named action the builder runs by tapping its row, such as "Reset my
/// daily limit". Unlike a health check it never runs by itself.
public struct DeveloperAction: Sendable, Identifiable {
    public var id: String { name }
    /// What the row says ("Reset my daily limit").
    public var name: String
    /// Does it, and says in a sentence what happened.
    public var run: @Sendable () async -> DeveloperHealthCheck.Outcome

    public init(_ name: String, run: @escaping @Sendable () async -> DeveloperHealthCheck.Outcome) {
        self.name = name
        self.run = run
    }
}

/// What the host puts in its Developer menu. Every part is optional: a part
/// the host leaves out is not shown.
public struct DeveloperMenuConfiguration: Sendable {
    /// Which builds offer the menu.
    public var availability: DeveloperMenuAvailability
    /// Whether the account signed in to the host is the builder's own. When
    /// it answers true the menu is offered in every build, TestFlight and
    /// the App Store included, and the plan picked in it is in force there
    /// too. The host decides how it knows (a mark its server keeps on the
    /// account, or `ICloudOwnerCheck` for an app with no server). Asked at launch and whenever the host calls
    /// `Beacon.refreshDeveloperMenuOwner()`. `.never` still means never.
    public var isOwner: (@Sendable () async -> Bool)?
    /// Puts the app back to the start of onboarding.
    public var runOnboardingAgain: (@MainActor @Sendable () -> Void)?
    /// The plans the builder can switch between, built from the host's
    /// subscription setup.
    public var plans: [DeveloperPlan]
    /// Named checks run when the menu opens and on Run again.
    public var healthChecks: [DeveloperHealthCheck]
    /// Named actions, each run only when the builder taps its row.
    public var actions: [DeveloperAction]
    /// What a reset erases, in the builder's words ("every entry, your
    /// settings and your sign-in"). Shown in the confirmation.
    public var resetErases: String
    /// Erases the host's data, back to a fresh install. Beacon clears its own
    /// remembered settings after it.
    public var resetToFreshInstall: (@Sendable () async throws -> Void)?
    /// Whether the menu has Report a problem, which opens the report sheet. On by default. Turn it off in an app
    /// that offers the report flow nowhere else, so the menu does not open a sheet whose reports go nowhere.
    public var offersReport: Bool

    public init(availability: DeveloperMenuAvailability = .automatic,
                isOwner: (@Sendable () async -> Bool)? = nil,
                runOnboardingAgain: (@MainActor @Sendable () -> Void)? = nil,
                plans: [DeveloperPlan] = [],
                healthChecks: [DeveloperHealthCheck] = [],
                actions: [DeveloperAction] = [],
                resetErases: String = "everything this app keeps on this device",
                resetToFreshInstall: (@Sendable () async throws -> Void)? = nil,
                offersReport: Bool = true) {
        self.availability = availability
        self.isOwner = isOwner
        self.runOnboardingAgain = runOnboardingAgain
        self.plans = plans
        self.healthChecks = healthChecks
        self.actions = actions
        self.resetErases = resetErases
        self.resetToFreshInstall = resetToFreshInstall
        self.offersReport = offersReport
    }
}

/// The builder's plan choice, remembered on this device.
public struct DeveloperPlanStore: @unchecked Sendable {
    public static let defaultsKey = "beacon.developer-plan"
    /// Stored when the builder picks the real answer, so it is not mistaken
    /// for "never picked", which means the development default.
    static let realAnswer = "beacon.real-answer"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The plan in force: the builder's pick, else the plan marked as the
    /// development default. Nil means the subscription service's real answer.
    public func plan(from plans: [DeveloperPlan]) -> DeveloperPlan? {
        switch defaults.string(forKey: Self.defaultsKey) {
        case Self.realAnswer?: nil
        case let id?: plans.first { $0.id == id }
        case nil: plans.first { $0.isDefaultForDevelopment }
        }
    }

    /// Pick a plan, or nil for the real answer.
    public func choose(_ plan: DeveloperPlan?) {
        defaults.set(plan?.id ?? Self.realAnswer, forKey: Self.defaultsKey)
    }

    /// The entitlements to use instead of the real answer, or nil for the
    /// real answer. Always nil when the menu is not offered, so a TestFlight
    /// or App Store copy never sees a pretend plan unless the builder's own
    /// account is signed in to it.
    public func entitlementOverride(plans: [DeveloperPlan], menuOffered: Bool) -> Set<String>? {
        guard menuOffered else { return nil }
        return plan(from: plans)?.entitlements
    }
}

/// Every setting Beacon remembers on a device shares one prefix, so a reset
/// to a fresh install can clear them all without a list to keep in step.
public enum BeaconDefaults {
    public static let prefix = "beacon."

    /// Removes every Beacon setting: the walkthrough seen, the plan choice,
    /// consent, the anonymous reporter's name.
    public static func removeAll(from defaults: UserDefaults = .standard) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}
