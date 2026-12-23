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

    /// Criterion: an action is named by its row, runs only when called, and reports what happened.
    @Test func anActionRunsOnlyWhenCalledAndSaysWhatHappened() async {
        let ran = Counter()
        let action = DeveloperAction("Reset my daily limit") {
            await ran.add()
            return .ok("Your limit is back to zero.")
        }
        let menu = DeveloperMenuConfiguration(actions: [action])
        #expect(menu.actions.map(\.id) == ["Reset my daily limit"])
        #expect(await ran.count == 0)
        #expect(await menu.actions[0].run() == .ok("Your limit is back to zero."))
        #expect(await ran.count == 1)
        #expect(DeveloperMenuConfiguration().actions.isEmpty)
    }

    /// Criterion: the menu has Report a problem unless the host turns it off.
    @Test func reportAProblemIsOnUnlessTheHostTurnsItOff() {
        #expect(DeveloperMenuConfiguration().offersReport)
        #expect(!DeveloperMenuConfiguration(offersReport: false).offersReport)
    }
}

/// Counts calls from a sendable closure.
private actor Counter {
    var count = 0
    func add() { count += 1 }
}
