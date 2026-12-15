import Testing
import StoreKit
@testable import Beacon

@Suite("Who a build offers reporting to")
struct AvailabilityTests {

    @Test func theAppStoreEnvironmentSaysWhichKindOfBuildThisIs() {
        #expect(DistributionChannel.channel(for: .xcode) == .development)
        #expect(DistributionChannel.channel(for: .sandbox) == .testFlight)
        #expect(DistributionChannel.channel(for: .production) == .appStore)
    }

    /// The point of `.testBuilds`: a customer who bought the app never
    /// sees a button that files into a repository they can't open.
    @Test func testBuildsOnlyKeepsReportingOutOfTheAppStore() {
        #expect(!DistributionChannel.appStore.offers(.testBuilds))
        #expect(DistributionChannel.testFlight.offers(.testBuilds))
        #expect(DistributionChannel.development.offers(.testBuilds))
    }

    @Test func everyoneMeansEveryone() {
        #expect(DistributionChannel.appStore.offers(.everyone))
    }

    /// Criterion: the Developer menu is offered only to development builds
    /// on `.automatic`, and the host override wins either way.
    @Test func theDeveloperMenuIsForDevelopmentBuildsUnlessTheHostSaysOtherwise() {
        #expect(DistributionChannel.development.offersDeveloperMenu(.automatic))
        #expect(!DistributionChannel.testFlight.offersDeveloperMenu(.automatic))
        #expect(!DistributionChannel.appStore.offersDeveloperMenu(.automatic))
        #expect(DistributionChannel.appStore.offersDeveloperMenu(.always))
        #expect(!DistributionChannel.development.offersDeveloperMenu(.never))
    }

    /// Criterion: the builder's own account opens the Developer menu in
    /// every build, TestFlight and the App Store included, and `.never`
    /// still means never.
    @Test func theBuildersOwnAccountOpensTheDeveloperMenuInEveryBuild() {
        #expect(DistributionChannel.testFlight.offersDeveloperMenu(.automatic, ownerSignedIn: true))
        #expect(DistributionChannel.appStore.offersDeveloperMenu(.automatic, ownerSignedIn: true))
        #expect(!DistributionChannel.testFlight.offersDeveloperMenu(.automatic, ownerSignedIn: false))
        #expect(!DistributionChannel.appStore.offersDeveloperMenu(.never, ownerSignedIn: true))
    }

    /// Criterion: the builder's label goes on development builds only, and
    /// only while the host's setting is on. Never TestFlight or the App Store.
    @Test func onlyADevelopmentBuildsReportsAreTheBuilders() {
        #expect(DistributionChannel.development.marksReportsFromBuilder(true))
        #expect(!DistributionChannel.testFlight.marksReportsFromBuilder(true))
        #expect(!DistributionChannel.appStore.marksReportsFromBuilder(true))
        #expect(!DistributionChannel.development.marksReportsFromBuilder(false), "setting off")
    }

    // Criterion: a build installed from the builder's computer counts as development on iOS,
    // whatever the App Store record says; without a profile the App Store record decides.
    @Test func aProvisioningProfileMeansDevelopmentOnIOS() {
        #if os(iOS)
        #expect(DistributionChannel.channel(hasProvisioningProfile: true) == .development)
        #else
        #expect(DistributionChannel.channel(hasProvisioningProfile: true) == nil)
        #endif
        #expect(DistributionChannel.channel(hasProvisioningProfile: false) == nil)
        #expect(!DistributionChannel.hasEmbeddedProvisioningProfile(bundle: Bundle(for: Marker.self)))
    }
}

private final class Marker {
    /// Criterion: while the owner check is still answering, Beacon says it
    /// has not settled, so an app does not show its paywall to the builder's
    /// own account for a moment before the answer arrives.
    @MainActor @Test func accessIsUnsettledUntilTheOwnerCheckAnswers() async {
        let availability = BeaconAvailability()
        let gate = AsyncStream<Void>.makeStream()
        let menu = DeveloperMenuConfiguration(isOwner: {
            for await _ in gate.stream { break }
            return true
        })
        #expect(!availability.isSettled)
        let running = Task { await availability.resolve(for: .testBuilds, developerMenu: menu) }
        while availability.channel == nil { await Task.yield() }
        #expect(!availability.isSettled)
        gate.continuation.yield()
        await running.value
        #expect(availability.isSettled)
        #expect(availability.isDeveloperMenuOffered)
    }
}
