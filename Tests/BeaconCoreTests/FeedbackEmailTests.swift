import Foundation
import Testing
@testable import BeaconCore

@Suite("The feedback email")
struct FeedbackEmailTests {
    let app = AppIdentity(name: "Harbour", bundleIdentifier: "ca.upcoast.harbour", version: "1.4", build: "212")
    let device = EnvironmentSnapshot(operatingSystem: "iOS", osVersion: "26.1", deviceModel: "iPhone17,1",
                                     locale: "en_CA", timeZone: "America/Vancouver")

    @Test("It is addressed to the app's address and names the app in the subject")
    func itGoesToTheAppsAddress() {
        let email = FeedbackEmail(recipient: "harbour@example.com", app: app, environment: device)
        #expect(email.recipient == "harbour@example.com")
        #expect(email.subject == "Harbour feedback")
    }

    @Test("The draft opens with room to write, then one line naming the version and device")
    func theDraftSaysWhereItCameFrom() {
        let email = FeedbackEmail(recipient: "harbour@example.com", app: app, environment: device)
        #expect(email.body == "\n\n\nHarbour 1.4 (212), iPhone17,1, iOS 26.1")
    }

    @Test("The draft carries nothing about the person or the device beyond that line")
    func theDraftCarriesNothingElse() {
        let email = FeedbackEmail(recipient: "harbour@example.com", app: app, environment: device)
        for absent in ["en_CA", "America/Vancouver", "ca.upcoast.harbour"] {
            #expect(!email.body.contains(absent))
            #expect(!email.subject.contains(absent))
        }
    }

    @Test("Parts the host did not supply are left out of the line")
    func missingPartsAreLeftOut() {
        let email = FeedbackEmail(recipient: "a@example.com", app: AppIdentity(name: "Harbour", version: "1.4"),
                                  environment: EnvironmentSnapshot())
        #expect(email.body == "\n\n\nHarbour 1.4")
        #expect(FeedbackEmail(recipient: "a@example.com", app: AppIdentity(),
                              environment: EnvironmentSnapshot()).subject == "Feedback")
    }

    @Test("The system version reads as a version, in the wording a device reports it")
    func theSystemVersionLosesItsLabel() {
        let phone = EnvironmentSnapshot(operatingSystem: "iOS", osVersion: "Version 26.1 (Build 23B85)",
                                        deviceModel: "iPhone17,1")
        let email = FeedbackEmail(recipient: "harbour@example.com", app: app, environment: phone)
        #expect(email.body.hasSuffix("Harbour 1.4 (212), iPhone17,1, iOS 26.1 (Build 23B85)"))
    }

    @Test("The mailto link carries the address, the subject and the draft")
    func theLinkCarriesTheDraft() throws {
        let email = FeedbackEmail(recipient: "harbour@example.com", app: app, environment: device)
        let link = try #require(email.mailtoURL)
        let parts = try #require(URLComponents(url: link, resolvingAgainstBaseURL: false))
        #expect(parts.scheme == "mailto")
        #expect(parts.path == "harbour@example.com")
        #expect(parts.queryItems?.first { $0.name == "subject" }?.value == email.subject)
        #expect(parts.queryItems?.first { $0.name == "body" }?.value == email.body)
        #expect(!link.absoluteString.contains(" "))
    }

    @Test("An app takes feedback by email only when it sets an address")
    func theAddressIsOptIn() {
        struct None: ReportTransport {
            var destinationDescription: String { "" }
            func submit(_ submission: ReportSubmission) async throws -> SubmissionReceipt {
                SubmissionReceipt(summary: "")
            }
        }
        let silent = BeaconConfiguration(app: app, organizationName: "Harbour", currentReporter: { nil },
                                         transport: None())
        #expect(silent.feedbackEmailAddress == nil)
        let open = BeaconConfiguration(app: app, organizationName: "Harbour", currentReporter: { nil },
                                       transport: None(), feedbackEmailAddress: "harbour@example.com")
        #expect(open.feedbackEmailAddress == "harbour@example.com")
    }
}
