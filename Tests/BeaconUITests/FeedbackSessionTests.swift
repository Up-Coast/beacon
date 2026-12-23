// The session behind the sheet: who a report is from, and what dropping a
// file does. Everything here runs without a window.

import Testing
import Foundation
import BeaconCore
import BeaconDiagnostics
@testable import BeaconGitHub
@testable import BeaconUI

private struct NoTransport: ReportTransport {
    var destinationDescription: String { "nowhere" }
    func submit(_ submission: ReportSubmission) async throws -> SubmissionReceipt {
        SubmissionReceipt(summary: "ok")
    }
}

private final class Memory: ConsentStoring, @unchecked Sendable {
    var records: [String: ConsentRecord] = [:]
    func record(for accountID: String) -> ConsentRecord? { records[accountID] }
    func save(_ record: ConsentRecord) { records[record.accountID] = record }
}

private func makeStore() -> UserDefaultsReporterIdentityStore {
    UserDefaultsReporterIdentityStore(
        defaults: UserDefaults(suiteName: "beacon.tests.\(UUID().uuidString)")!)
}

@MainActor
private func makeSession(host: Reporter? = .anonymous(deviceID: "abc"),
                         store: UserDefaultsReporterIdentityStore = makeStore(),
                         consent: Memory = Memory()) -> FeedbackSession {
    let archive = FileManager.default.temporaryDirectory
        .appendingPathComponent("beacon-ui-tests-\(UUID().uuidString)")
    return FeedbackSession(configuration: BeaconConfiguration(
        app: AppIdentity(name: "Test", bundleIdentifier: "test.app", version: "1", build: "1"),
        organizationName: "the team",
        currentReporter: { host },
        transport: NoTransport(),
        consentStore: consent,
        identityStore: store,
        reportArchiveDirectory: archive))
}

@MainActor
@Suite("Who a report is from")
struct IdentitySessionTests {

    /// Criterion: entered once, never again. Saved values fill in the next report.
    @Test func whatWasGivenOnceIsFilledInOnTheNextSheet() {
        let store = makeStore()
        let first = makeSession(store: store)
        first.allowsContact = true
        first.name = "Sam"
        first.contact = "sam@example.com"
        first.acceptConsent()

        let next = makeSession(store: store)
        #expect(next.allowsContact)
        #expect(next.name == "Sam")
        #expect(next.contact == "sam@example.com")
        #expect(next.draftReport().reporter.displayName == "Sam")
        #expect(next.draftReport().reporter.contact == "sam@example.com")
    }

    /// Criterion: the Developer menu's reset clears the saved name and email.
    @Test func resettingBeaconsSettingsForgetsTheSavedNameAndEmail() {
        let name = "beacon.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = UserDefaultsReporterIdentityStore(defaults: defaults)
        let first = makeSession(store: store)
        first.allowsContact = true
        first.name = "Sam"
        first.acceptConsent()
        #expect(store.load() != nil)

        BeaconDefaults.removeAll(from: defaults)

        #expect(store.load() == nil)
        #expect(makeSession(store: store).name.isEmpty)
    }

    @Test func clearingForgetsItOnThisDevice() {
        let store = makeStore()
        let session = makeSession(store: store)
        session.allowsContact = true
        session.name = "Sam"
        session.contact = "sam@example.com"
        session.acceptConsent()
        session.clearIdentity()

        #expect(store.load() == nil)
        #expect(makeSession(store: store).name.isEmpty)
        #expect(session.draftReport().reporter.displayName == nil)
    }

    /// Criterion: contact goes in the report only when the box is checked;
    /// unchecked with nobody signed in, the report is anonymous.
    @Test func theContactGoesOnlyWhenTheBoxIsChecked() {
        let session = makeSession()
        #expect(!session.allowsContact, "unchecked by default")
        session.name = "Sam"
        session.contact = "sam@example.com"

        let unchecked = session.draftReport().reporter
        #expect(unchecked.isAnonymous)
        #expect(unchecked.displayName == nil)
        #expect(unchecked.contact == nil)

        session.allowsContact = true
        #expect(session.draftReport().reporter.contact == "sam@example.com")
        #expect(session.draftReport().reporter.displayName == "Sam")
    }

    /// Criterion: a signed-in account is included and disclosed; the
    /// report is not anonymous, and its contact still waits on the box.
    @Test func aSignedInAccountIsNamedAndTheReportIsNotAnonymous() {
        let store = makeStore()
        let host = Reporter(accountID: "pat@example.com", displayName: "Pat", contact: "pat@example.com")
        let session = makeSession(host: host, store: store)

        #expect(session.signedInAccount == "pat@example.com")
        #expect(session.words.signedInNote(accountID: "pat@example.com").contains("pat@example.com"))
        let report = session.draftReport()
        #expect(!report.reporter.isAnonymous)
        #expect(report.reporter.displayName == "Pat")
        #expect(report.reporter.contact == nil, "not contactable until the box is checked")
        let body = IssueRenderer.render(report, index: nil).body
        #expect(body.contains("| Signed in as | `pat@example.com` |"))
        #expect(!body.contains("Reported anonymously"))

        session.allowsContact = true
        #expect(session.draftReport().reporter.contact == "pat@example.com")
    }

    /// Criterion: on the relay route, unchecked sends `anonymous` with no
    /// contact; checked carries the email as `contact`.
    @Test func theRelayPayloadFollowsTheContactChoice() {
        let relay = RelayTransport(endpoint: URL(string: "https://example.invalid/beacon")!, appToken: "t")
        func payload(_ session: FeedbackSession) -> [String: Any] {
            let report = session.draftReport()
            return relay.payload(for: ReportSubmission(
                report: report, issue: IssueRenderer.render(report, index: nil), attachments: []))
        }
        let session = makeSession()
        session.name = "Sam"
        session.contact = "sam@example.com"
        let anonymous = payload(session)
        #expect(anonymous["anonymous"] as? Bool == true)
        #expect(anonymous["contact"] == nil)
        #expect((anonymous["body"] as? String)?.contains("Sam") == false)

        session.allowsContact = true
        let named = payload(session)
        #expect(named["contact"] as? String == "sam@example.com")
        #expect((named["body"] as? String)?.contains("Reported by **Sam**") == true)
    }

    /// Criterion: GitHub is opt-in. No sign-in is offered unless the app passed a GitHub account.
    @Test func gitHubSignInIsOfferedOnlyWhenTheAppTurnedItOn() {
        let session = makeSession()
        #expect(!session.offersGitHubSignIn(nil))
        #expect(session.offersGitHubSignIn(GitHubAccount(clientID: "c", service: "beacon.test.\(UUID().uuidString)")))
    }

    /// Criterion: the builder's build marks the report, and hold is a choice there only.
    @Test func theBuildersBuildMarksTheReportAndCanHoldIt() {
        let tester = makeSession()
        #expect(!tester.isBuilderBuild)
        tester.holdsForBuilder = true
        #expect(tester.draftReport().fromBuilder == nil, "hold means nothing on a tester's build")

        let archive = FileManager.default.temporaryDirectory.appendingPathComponent("beacon-ui-\(UUID().uuidString)")
        let builder = FeedbackSession(configuration: BeaconConfiguration(
            app: AppIdentity(name: "Test"), organizationName: "t",
            currentReporter: { .anonymous(deviceID: "abc") }, transport: NoTransport(),
            consentStore: Memory(), identityStore: makeStore(), reportArchiveDirectory: archive),
            isBuilderBuild: true)
        #expect(builder.draftReport().fromBuilder == .buildNow)
        builder.holdsForBuilder = true
        #expect(builder.draftReport().fromBuilder == .hold)
    }

    @Test func anAnonymousInstallHasNoAccountToName() {
        #expect(makeSession().signedInAccount == nil)
    }

    @Test func nothingBlocksAReportWithNoName() {
        let session = makeSession()
        session.kind = .feedback
        session.feedback.message = "The export button is easy to find and it works well."
        #expect(CompletenessRules.blocking(session.draftReport(), offersAreas: false).isEmpty)
    }

    @Test func aGitHubAccountTakesOverAsTheReporter() {
        let session = makeSession()
        session.name = "Typed"
        session.adoptGitHub(Reporter(accountID: "octocat", displayName: "Mona", contact: "@octocat"))
        #expect(session.draftReport().reporter.accountID == "octocat")
        #expect(session.draftReport().reporter.displayName == "Mona")
    }
}

@MainActor
@Suite("Dropping files on the attachments step")
struct DropSessionTests {

    private func tempFile(_ name: String, bytes: Int = 16) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("beacon-drop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try Data(count: bytes).write(to: url)
        return url
    }

    @Test func aReadableFileIsAttached() throws {
        let session = makeSession()
        #expect(session.addFiles([try tempFile("notes.txt")]) == nil)
        #expect(session.attachments.map(\.filename) == ["notes.txt"])
        #expect(session.attachments.first?.kind == .userFile)
    }

    @Test func anUnreadableTypeGetsTheSameSentenceAsThePicker() throws {
        let session = makeSession()
        let url = try tempFile("app.dmg")
        #expect(session.addFiles([url]) == AcceptedFormats.refusal(for: url))
        #expect(session.attachments.isEmpty)
        #expect(session.attachmentProblem == AcceptedFormats.refusal(for: url))
    }

    @Test func aFolderIsRefused() throws {
        let session = makeSession()
        let folder = try tempFile("a.txt").deletingLastPathComponent()
        #expect(session.addFiles([folder]) == AcceptedFormats.folderRefusal)
    }

    @Test func anOversizedFileIsRefusedAndTheRestStillGoIn() throws {
        let session = makeSession()
        let big = try tempFile("big.pdf", bytes: AcceptedFormats.maximumFileBytes + 1)
        let small = try tempFile("small.txt")
        let refusal = session.addFiles([big, small])
        #expect(refusal?.contains("big.pdf") == true)
        #expect(session.attachments.map(\.filename) == ["small.txt"])
    }
}

/// Keeps what was submitted, and refuses when told to.
private final class RecordingTransport: ReportTransport, @unchecked Sendable {
    struct Unreachable: Error {}
    var submissions: [ReportSubmission] = []
    var refuses = false
    var destinationDescription: String { "a recording" }
    func submit(_ submission: ReportSubmission) async throws -> SubmissionReceipt {
        if refuses { throw Unreachable() }
        submissions.append(submission)
        return SubmissionReceipt(summary: "ok")
    }
}

@MainActor
@Suite("The one-screen feedback form")
struct FeedbackFormSessionTests {
    private let transport = RecordingTransport()
    private let consent = Memory()

    private func makeFormSession() -> FeedbackSession {
        let archive = FileManager.default.temporaryDirectory
            .appendingPathComponent("beacon-ui-tests-\(UUID().uuidString)")
        return FeedbackSession(configuration: BeaconConfiguration(
            app: AppIdentity(name: "Test", bundleIdentifier: "test.app", version: "1", build: "2"),
            organizationName: "the team",
            currentReporter: { .anonymous(deviceID: "abc") },
            transport: transport,
            settings: { [SettingEntry(name: "theme", value: "dark")] },
            consentStore: consent,
            identityStore: makeStore(),
            reportArchiveDirectory: archive))
    }

    /// Criterion: Send files the message as feedback, with the app and build and without the log or settings.
    @Test func sendFilesTheMessageAsFeedbackWithoutTheLogOrSettings() async {
        let session = makeFormSession()
        BeaconLog.shared.info("a line that must not travel", category: "test")
        await session.sendFeedback("  I love the weekly view, thank you.  ")

        let sent = transport.submissions.first?.report
        #expect(transport.submissions.count == 1)
        #expect(sent?.body == .feedback(FeedbackBody(message: "I love the weekly view, thank you.")))
        #expect(sent?.context.app.build == "2")
        #expect(sent?.context.log.isEmpty == true)
        #expect(sent?.context.settings.isEmpty == true)
        #expect(sent?.context.environment.memoryGB == nil)
        #expect(sent?.context.environment.freeDiskGB == nil)
        #expect(sent?.context.environment.deviceModel.isEmpty == false)
        #expect(sent?.attachments.isEmpty == true)
        #expect(sent?.impact == nil)
        #expect(sent?.consentVersion == FeedbackFormNotice.version)
        #expect(session.step == .done)
        #expect(session.receipt?.isFiled == true)
    }

    /// Criterion: a message that says too little is not sent, and the form has a sentence to show.
    @Test func aMessageThatSaysTooLittleIsNotSent() async {
        let session = makeFormSession()
        await session.sendFeedback(" ok ")
        #expect(transport.submissions.isEmpty)
        #expect(session.blockingIssues.first?.field == .message)
        #expect(session.step != .done)
    }

    /// Criterion: when sending fails the form is told it was not filed, and sending again works.
    @Test func aFailedSendIsNotReportedAsSentAndCanBeTriedAgain() async {
        let session = makeFormSession()
        transport.refuses = true
        await session.sendFeedback("The planner is slow to open today.")
        #expect(session.step == .done)
        #expect(session.receipt?.isFiled == false)

        transport.refuses = false
        await session.sendFeedback("The planner is slow to open today.")
        #expect(session.receipt?.isFiled == true)
        #expect(transport.submissions.count == 1)
    }

    /// Criterion: sending feedback does not record that the person accepted the full notice.
    @Test func sendingFeedbackDoesNotRecordAcceptanceOfTheNotice() async {
        let session = makeFormSession()
        await session.sendFeedback("Please add a dark icon option.")
        #expect(consent.records.isEmpty)
    }

    /// Criterion: the line under the box names who receives the message.
    @Test func theLineUnderTheBoxNamesWhoReceivesIt() {
        #expect(FeedbackFormNotice.text(organization: "the Example team").contains("the Example team"))
    }

    /// Criterion: the ticket states no impact and no on-device model, because the person was asked neither.
    @Test func theTicketStatesNoImpactTheyNeverChose() async throws {
        let session = makeFormSession()
        await session.sendFeedback("The planner is slow to open today.")
        let report = try #require(transport.submissions.first?.report)
        let issue = IssueRenderer.render(report, index: nil)
        #expect(issue.labels == ["beacon", "type:feedback"])
        #expect(!issue.body.contains("How much this affects them"))
        #expect(!issue.body.contains("On-device model"))
        #expect(issue.body.contains("The planner is slow to open today."))
        #expect(issue.body.contains("\"impact\" : \"\"") || issue.body.contains("\"impact\": \"\""))
    }
}
