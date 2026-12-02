import Testing
import Foundation
import BeaconCore
@testable import BeaconUI

/// The walkthrough is one card that says how to report in this app, with
/// what is collected as links rather than more screens.
@Suite struct WalkthroughTests {
    /// Criterion: the walkthrough is one screen. It has one message and no pages to move through.
    @Test func theWalkthroughIsOneCardWithOneMessage() {
        let card = BeaconWalkthrough(appName: "Neori", wayIn: .shake)
        let mirror = Mirror(reflecting: card)
        #expect(!mirror.children.contains { $0.label == "_page" }, "no page state: nothing to swipe through")
        #expect(card.message.body.contains("Neori"))
    }

    /// Criterion: on a phone with shake on, the card says to shake and report.
    @Test func withShakeTheCardSaysToShakeThePhone() {
        let card = BeaconWalkthrough(appName: "Neori", wayIn: .shake)
        #expect(card.message.title.contains("Shake your phone"))
        #expect(card.message.body.contains("shake your phone and report it"))
    }

    /// Criterion: where there is no shake, the card names the way that platform opens the report.
    @Test func withoutShakeItNamesTheButton() {
        let floating = BeaconWalkthrough(appName: "Coast", wayIn: .floatingButton)
        #expect(floating.message.title.contains("\(PlatformWording.press) the Beacon button"))
        let own = BeaconWalkthrough(appName: "Coast", wayIn: .hostButton)
        #expect(own.message.body.contains("Report a problem"))
    }

    @Test func theWayInPrefersShakeThenTheFloatingButton() {
        #expect(ReportWayIn(opensOnShake: true, showsFloatingButton: true) == .shake)
        #expect(ReportWayIn(opensOnShake: false, showsFloatingButton: true) == .floatingButton)
        #expect(ReportWayIn(opensOnShake: false, showsFloatingButton: false) == .hostButton)
    }

    /// Criterion: what is collected is a web link on the card, a full https URL.
    @Test func whatIsCollectedIsAWebLink() {
        #expect(BeaconWalkthrough.links.contains { $0.url.absoluteString.hasSuffix("/what-is-collected/") })
        #expect(BeaconWalkthrough.links.allSatisfy { $0.url.scheme == "https" })
    }
}
