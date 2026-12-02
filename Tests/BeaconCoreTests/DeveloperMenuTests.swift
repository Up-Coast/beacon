import Testing
import Foundation
@testable import BeaconCore

@Suite("The version line and the Developer menu's remembered choices")
struct DeveloperMenuTests {

    /// A fresh, empty settings store for one test, removed when it ends.
    func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "beacon-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    let free = DeveloperPlan(id: "free", title: "Free")
    let paid = DeveloperPlan(id: "paid", title: "Paid", entitlements: ["pro"],
                             isDefaultForDevelopment: true)

    /// Criterion: every build shows "Version <short version> (<build>)".
    @Test func theVersionLineNamesTheVersionAndTheBuild() {
        let app = AppIdentity(name: "Neori", version: "1.4", build: "212")
        #expect(app.versionLine == "Version 1.4 (212)")
    }

    /// Criterion: a build put straight onto a phone starts on the paid plan.
    @Test func aDevelopmentInstallStartsOnThePlanMarkedAsTheDefault() {
        withDefaults { defaults in
            let store = DeveloperPlanStore(defaults: defaults)
            #expect(store.entitlementOverride(plans: [free, paid], menuOffered: true) == ["pro"])
        }
    }

    @Test func theBuildersPickWinsAndTheRealAnswerMeansNoOverride() {
        withDefaults { defaults in
            let store = DeveloperPlanStore(defaults: defaults)
            store.choose(free)
            #expect(store.entitlementOverride(plans: [free, paid], menuOffered: true) == [])
            store.choose(nil)
            #expect(store.entitlementOverride(plans: [free, paid], menuOffered: true) == nil)
        }
    }

    /// Criterion: TestFlight and the App Store always get the real answer.
    @Test func thePlanIsIgnoredWhenTheMenuIsNotOffered() {
        withDefaults { defaults in
            let store = DeveloperPlanStore(defaults: defaults)
            store.choose(free)
            #expect(store.entitlementOverride(plans: [free, paid], menuOffered: false) == nil)
        }
    }

    /// Criterion: a reset clears Beacon's own keys (walkthrough seen, plan
    /// choice) and leaves the host's alone; the plan falls back to the default.
    @Test func aResetClearsBeaconsKeysAndNothingElse() {
        withDefaults { defaults in
            let store = DeveloperPlanStore(defaults: defaults)
            store.choose(free)
            defaults.set(true, forKey: "beacon.walkthrough.seen")
            defaults.set("kept", forKey: "host.setting")

            BeaconDefaults.removeAll(from: defaults)

            #expect(defaults.object(forKey: "beacon.walkthrough.seen") == nil)
            #expect(defaults.object(forKey: DeveloperPlanStore.defaultsKey) == nil)
            #expect(defaults.string(forKey: "host.setting") == "kept")
            #expect(store.plan(from: [free, paid]) == paid)
        }
    }

    /// Criterion: a host that put nothing in the menu is never offered it.
    @Test func anEmptyMenuIsNeverOffered() {
        #expect(DeveloperMenuConfiguration(availability: .always).effectiveAvailability == .never)
        #expect(DeveloperMenuConfiguration(plans: [paid]).effectiveAvailability == .automatic)
    }
}

@Suite("Which way in each platform has by default")
struct ReportWayInDefaultsTests {
    /// Criterion: no floating button on iOS by default (shake replaces it);
    /// macOS keeps its button.
    @Test func theFloatingButtonDefaultFollowsThePlatform() {
        #if os(iOS)
        #expect(!BeaconConfiguration.defaultShowsFloatingButton)
        #expect(BeaconConfiguration.defaultOpensReportOnShake)
        #else
        #expect(BeaconConfiguration.defaultShowsFloatingButton)
        #expect(!BeaconConfiguration.defaultOpensReportOnShake)
        #endif
    }
}
