// The state behind one report, from "something's wrong" to "it's filed".
//
// One object owns the whole session because the steps are not independent:
// what the reporter typed on the form decides what the review screen shows,
// which decides whether the on-device pass has anything to ask, which
// decides whether they see a questions step at all. Splitting that across
// screens is how a flow ends up able to submit an empty report.
//
// The order is fixed and short, because somebody in this flow is already
// annoyed: agree once, pick a kind, fill it in, read what's being sent,
// answer at most three questions, done.

import Foundation
import SwiftUI
import BeaconCore
import BeaconDiagnostics
import BeaconIntelligence
import BeaconCapture
import BeaconGitHub
import UniformTypeIdentifiers

@MainActor
@Observable
public final class FeedbackSession {

    public enum Step: Equatable {
        case consent
        case pickKind
        case form
        case review
        /// Only reached when the on-device pass came back with questions.
        case questions
        case sending
        case done
        /// Nobody is signed in, so there is nobody to follow up with.
        case noReporter
    }

    // MARK: What the reporter is doing

    public private(set) var step: Step = .pickKind
    public var kind: FeedbackKind = .bug

    public var bug = BugBody(steps: [""])
    public var feature = FeatureBody()
    public var change = ChangeBody()
    public var feedback = FeedbackBody()
    public var document = DocumentBody()
    public var title = ""
    public var impact: Impact = .slowed
    public var areaID: String?
    public var attachments: [Attachment] = []
    /// The email typed under "You can contact me". Rides on the report as
    /// the reporter's contact only while that box is checked.
    public var contact = ""
    /// The name typed under "You can contact me", remembered on this device
    /// with the email.
    public var name = ""
    /// "You can contact me for more information". Unchecked until the
    /// reporter checks it; remembered, with the name and email, for next time.
    public var allowsContact = false
    /// What went wrong with the last files added by choosing or dropping.
    public private(set) var attachmentProblem: String?

    /// Answers typed into the on-device pass's questions. Appended to the
    /// relevant field rather than replacing it — the reporter's first words
    /// are never overwritten by their second.
    public var answers: [String: String] = [:]

    // MARK: What the machine is doing

    public private(set) var blockingIssues: [CompletenessIssue] = []
    public private(set) var advisoryIssues: [CompletenessIssue] = []
    public private(set) var review: CompletenessReview?
    public private(set) var context: ReportContext?
    public private(set) var redactionFindings: [RedactionFinding] = []
    public private(set) var receipt: SubmissionReceipt?
    public private(set) var failure: String?
    public private(set) var isWorking = false
    public private(set) var workingMessage = ""

    public private(set) var recording: ScreenRecording?
    public var isRecording: Bool { recording != nil }
    /// Stops a recording the reporter forgot about at `maximumRecordingSeconds`.
    private var recordingLimit: Task<Void, Never>?

    // MARK: Wiring

    public let configuration: BeaconConfiguration
    let reviewer: any CompletenessReviewing
    let log: BeaconLog
    let archive: ReportArchive
    /// Set once at the start and kept, so the session's reporter can't
    /// change under it if the host signs somebody else in mid-report.
    public private(set) var reporter: Reporter?
    let startedAt = Date()

    /// The builder's own development build: the report is marked
    /// `todo`, and the sheet offers to hold it.
    public let isBuilderBuild: Bool
    /// "Hold this, don't build yet". Offered only on the builder's build.
    public var holdsForBuilder = false

    public init(configuration: BeaconConfiguration,
                isBuilderBuild: Bool = false,
                reviewer: any CompletenessReviewing = CompletenessReviewers.standard(),
                log: BeaconLog = .shared) {
        self.configuration = configuration
        self.isBuilderBuild = isBuilderBuild
        self.reviewer = reviewer
        self.log = log
        self.archive = ReportArchive(directory: configuration.reportArchiveDirectory)
        self.reporter = configuration.currentReporter()
        self.contact = reporter?.contact ?? ""
        if let remembered = configuration.identityStore.load() {
            name = remembered.name
            contact = remembered.email
            allowsContact = remembered.allowsContact
        }

        if reporter == nil {
            step = .noReporter
        } else if configuration.consentStore.needsAcceptance(
            accountID: reporter!.accountID, notice: configuration.consentNotice(for: reporter)) {
            step = .consent
        } else {
            step = .pickKind
        }
    }

    /// Called once the sheet is on screen. SwiftUI may construct a view's
    /// initial state more than once while deciding what to show; the log
    /// line belongs to the session the reporter actually sees.
    public func noteShown() {
        log.info("feedback session started", category: "beacon")
    }

    public var index: BeaconIndex? { configuration.index }
    public var notice: ConsentNotice { configuration.consentNotice(for: reporter) }
    /// The sentences that depend on where reports go.
    public var words: ReporterWords { configuration.reporterWords }

    /// Whether the on-device pass can run here, for the line the review
    /// screen shows. Read as state; no model call.
    public var reviewAvailability: ReviewAvailability { reviewer.availability() }

    // MARK: Moving through the steps

    /// Whether the sheet offers "You can contact me for more information".
    /// Every reporter gets it, signed in or not, except on the GitHub route,
    /// where the GitHub account already is the way to reach them.
    public var offersContactChoice: Bool { reporter != nil && words.asksForContact }

    /// The signed-in account the sheet must name, so the reporter knows the
    /// report is not anonymous. Nil for an anonymous install.
    public var signedInAccount: String? {
        guard let reporter, !reporter.isAnonymous else { return nil }
        return reporter.accountID
    }

    /// Whether the sheet offers GitHub sign-in: only when the app turned it
    /// on by passing a GitHub account, and nobody is signed in already.
    public func offersGitHubSignIn(_ account: GitHubAccount?) -> Bool {
        account != nil && signedInAccount == nil
    }

    /// Keep what the reporter typed, so the next report starts filled in.
    func rememberIdentity() {
        guard offersContactChoice else { return }
        configuration.identityStore.save(ReporterIdentity(
            name: name, email: contact, decided: true, allowsContact: allowsContact))
    }

    /// Forget the name and email, here and on this device.
    public func clearIdentity() {
        name = ""
        contact = ""
        allowsContact = false
        configuration.identityStore.clear()
    }

    /// The reporter signed in to GitHub from the sheet instead: that
    /// account becomes the reporter, with the name and email GitHub gave.
    public func adoptGitHub(_ account: Reporter) {
        reporter = account
        name = ""
        contact = account.contact ?? ""
        allowsContact = false
        if configuration.consentStore.needsAcceptance(
            accountID: account.accountID, notice: notice), step == .pickKind || step == .consent {
            step = .consent
        } else if step == .consent {
            step = .pickKind
        }
    }

    public func acceptConsent() {
        guard let reporter else { return }
        rememberIdentity()
        configuration.consentStore.save(ConsentRecord(
            acceptedVersion: notice.version,
            acceptedAt: Date(),
            accountID: reporter.accountID))
        step = .pickKind
    }

    public func choose(_ kind: FeedbackKind) {
        self.kind = kind
        step = .form
    }

    public func backToKinds() {
        step = .pickKind
    }

    /// Leaving the form: check the hard rules, collect the machine's half,
    /// and show the reporter everything that is about to be sent. The
    /// collection happens here rather than at send so the review screen can
    /// show real values instead of promising them.
    public func continueToReview() async {
        let offersAreas = BeaconIndex.offersAreas(index)
        blockingIssues = CompletenessRules.blocking(draftReport(), offersAreas: offersAreas)
        guard blockingIssues.isEmpty else { return }
        advisoryIssues = CompletenessRules.check(draftReport(), offersAreas: offersAreas).filter { !$0.blocking }

        isWorking = true
        workingMessage = "Collecting what's on \(PlatformWording.thisDevice)\u{2026}"
        context = await ContextCollector(configuration: configuration, log: log).collect()
        isWorking = false
        step = .review
    }

    public func backToForm() {
        step = .form
    }

    /// The send button. Runs the on-device pass first; if it has questions
    /// the reporter sees them, once. Answering is optional either way.
    public func submit() async {
        guard blockingIssues.isEmpty else { step = .form; return }

        // A document is read by triage, not by the on-device check, which
        // only judges a single bug or request.
        if review == nil, kind != .feedbackDocument, reviewAvailability.isAvailable {
            isWorking = true
            workingMessage = "Checking your report on \(PlatformWording.thisDevice)\u{2026}"
            let result = await reviewer.review(draftReport())
            review = result
            isWorking = false
            if !result.questions.isEmpty {
                step = .questions
                return
            }
        }
        await send()
    }

    /// From the questions screen: fold any answers in and send. Available
    /// whether or not they answered anything — the check asks, it never
    /// blocks.
    public func sendAnyway() async {
        applyAnswers()
        await send()
    }

    func applyAnswers() {
        for (key, value) in answers {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let field = ReportField(rawValue: key) else { continue }
            switch field {
            case .whatHappened: bug.whatHappened += "\n\n\(trimmed)"
            case .expected: bug.expected += "\n\n\(trimmed)"
            case .steps: bug.steps.append(trimmed)
            case .whatIWant: feature.whatIWant += "\n\n\(trimmed)"
            case .why: feature.why += "\n\n\(trimmed)"
            case .whatToChange: change.whatToChange += "\n\n\(trimmed)"
            case .instead: change.instead += "\n\n\(trimmed)"
            case .message: feedback.message += "\n\n\(trimmed)"
            default: break
            }
        }
        answers.removeAll()
    }

    func send() async {
        step = .sending
        isWorking = true
        workingMessage = "Sending\u{2026}"
        failure = nil
        rememberIdentity()

        var report = draftReport()
        report.review = review

        // The sweep runs last, over the finished text and every
        // attachment — after this point nothing is added, so nothing can
        // slip past it.
        let redactor = Redactor(hostSecrets: configuration.hostSecrets())
        var findings: [RedactionFinding] = []
        var sweptAttachments: [Attachment] = []
        for attachment in report.attachments {
            let result = redactor.sweep(attachment)
            sweptAttachments.append(result.attachment)
            findings += result.findings
        }
        report.attachments = sweptAttachments

        var draft = IssueRenderer.render(report, index: index, review: review)
        let sweptBody = redactor.sweep(draft.body, location: "your report")
        draft.body = sweptBody.text
        findings += sweptBody.findings
        redactionFindings = findings
        if !findings.isEmpty {
            log.warning("redaction removed \(findings.count) value(s) before sending",
                        category: "beacon")
        }

        let submission = ReportSubmission(report: report, issue: draft,
                                          attachments: report.attachments)

        // Saved before sent, always: the network is the part nobody
        // controls, and losing somebody's ten minutes of writing is not
        // an acceptable failure mode.
        var savedFolder: URL?
        do {
            savedFolder = try archive.save(submission).folder
        } catch {
            log.error("couldn't save the report locally: \(error.localizedDescription)",
                      category: "beacon")
        }

        do {
            let filed = try await configuration.transport.submit(submission)
            receipt = filed
            if let savedFolder { _ = try? archive.recordReceipt(filed, in: savedFolder) }
            log.info("report \(report.reference) filed", category: "beacon")
        } catch {
            let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            failure = detail
            receipt = SubmissionReceipt(
                summary: "\(detail)\n\nYour report is saved on \(PlatformWording.thisDevice)"
                    + (savedFolder.map { " at \(Redactor.redactHome($0.path))" } ?? "")
                    + ", so nothing you wrote is lost.",
                url: savedFolder,
                isFiled: false)
            log.error("report \(report.reference) could not be sent: \(detail)",
                      category: "beacon")
        }

        isWorking = false
        step = .done
    }

    // MARK: The one-screen feedback form

    /// True once `sendFeedback` is used: this session is the one-screen form, not the report flow.
    private var isOneScreenForm = false

    /// Sends `message` as feedback from the one-screen form: no kind to pick, no review step. It goes with the
    /// app's version and the device's model, system version, language, time zone, appearance and text size, and
    /// without the log, the settings or any file. Nothing is sent while the message says too little;
    /// `blockingIssues` then holds the sentence to show.
    ///
    /// The person is not asked how much it affects them and is not shown the full notice, so the report states no
    /// impact, records no acceptance, and carries `FeedbackFormNotice.version` as what they were told.
    public func sendFeedback(_ message: String) async {
        isOneScreenForm = true
        kind = .feedback
        feedback = FeedbackBody(message: message.trimmingCharacters(in: .whitespacesAndNewlines))
        blockingIssues = CompletenessRules.blocking(draftReport(), offersAreas: false)
        guard blockingIssues.isEmpty, reporter != nil else { return }
        // Memory, free space and motion settings explain a fault; a remark about the app does not need them.
        var device = EnvironmentProbe.snapshot()
        device.memoryGB = nil
        device.freeDiskGB = nil
        device.reducedMotion = nil
        device.onDeviceModel = ""
        context = ReportContext(app: configuration.app, environment: device)
        await send()
    }

    // MARK: The draft

    public func draftReport() -> FeedbackReport {
        let body: ReportBody = switch kind {
        case .bug: .bug(bug)
        case .featureRequest: .feature(feature)
        case .changeRequest: .change(change)
        case .feedback: .feedback(feedback)
        case .feedbackDocument: .document(document)
        }
        var resolvedArea = areaID
        if kind == .featureRequest {
            resolvedArea = feature.isNewArea ? BeaconIndex.newAreaID : feature.areaID
        }
        return FeedbackReport(
            id: reportID,
            startedAt: startedAt,
            reporter: reporterWithContact,
            title: title,
            body: body,
            impact: isOneScreenForm ? nil : impact,
            areaID: resolvedArea,
            attachments: attachments,
            context: context ?? ReportContext(app: configuration.app),
            consentVersion: isOneScreenForm ? FeedbackFormNotice.version : notice.version,
            review: review,
            fromBuilder: isBuilderBuild ? (holdsForBuilder ? .hold : .buildNow) : nil)
    }

    /// The session's reporter, carrying the name and email they typed only
    /// when they checked "You can contact me". Unchecked, an anonymous
    /// install stays anonymous and a signed-in account goes without a
    /// way to reach them.
    var reporterWithContact: Reporter {
        let sender = reporter ?? Reporter(accountID: "unknown")
        guard offersContactChoice else {
            var typed = sender
            typed.contact = ReporterIdentity.clean(contact)
            return typed
        }
        let typed = ReporterIdentity(name: name, email: contact)
        if sender.acceptsRememberedIdentity {
            return allowsContact ? sender.carrying(typed) : sender
        }
        var signedIn = sender
        signedIn.contact = allowsContact ? typed.cleanEmail : nil
        if allowsContact, let typedName = typed.cleanName { signedIn.displayName = typedName }
        return signedIn
    }

    /// Stable for the whole session, so the reference the reporter is shown
    /// is the one on the issue.
    let reportID = UUID()

    /// The rendered issue, for the review screen's "see exactly what's
    /// being sent" — the same renderer that files it, so what they read is
    /// what goes.
    public func previewIssue() -> IssueDraft {
        IssueRenderer.render(draftReport(), index: index, review: review)
    }

    // MARK: Attachments

    public func canAcceptMore(_ additionalBytes: Int) -> Bool {
        attachments.reduce(0, { $0 + $1.byteCount }) + additionalBytes
            <= AcceptedFormats.maximumTotalBytes
    }

    /// Add files the reporter chose or dropped: the one path both take, so
    /// the same types, sizes and sentences apply. Returns the last refusal,
    /// and keeps it in `attachmentProblem` for the sheet to show.
    @discardableResult
    public func addFiles(_ urls: [URL]) -> String? {
        var problem: String?
        for url in urls {
            // A file chosen or dropped is reachable only inside this scope
            // when the app is sandboxed.
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let refusal = addFile(at: url) { problem = refusal }
        }
        attachmentProblem = problem
        return problem
    }

    /// Add a file the reporter chose. Refuses what nobody downstream could
    /// read, and says why.
    @discardableResult
    public func addFile(at url: URL) -> String? {
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            return AcceptedFormats.folderRefusal
        }
        guard AcceptedFormats.accepts(url) else { return AcceptedFormats.refusal(for: url) }
        guard let data = try? Data(contentsOf: url) else {
            return "That file couldn't be read from disk."
        }
        return admit([Attachment(kind: .userFile, filename: url.lastPathComponent, data: data)])
    }

    /// The one place the size limits are applied, whatever produced the
    /// attachments — a chosen file, a picked photo, a finished recording.
    /// Returns the sentence to show when they don't fit, nil when they do.
    func admit(_ produced: [Attachment]) -> String? {
        if let refusal = AcceptedFormats.sizeRefusal(
            for: produced, alreadyAttached: attachments.reduce(0) { $0 + $1.byteCount }) {
            return refusal
        }
        attachments += produced
        return nil
    }

    public func remove(_ attachment: Attachment) {
        attachments.removeAll { $0.id == attachment.id }
    }

    // MARK: Capture

    public func takeScreenshot() async -> String? {
        do {
            return admit([try await ScreenCapturer().screenshot()])
        } catch {
            log.warning("screenshot failed: \(Self.sentence(for: error))", category: "beacon")
            return Self.sentence(for: error)
        }
    }

    public func startRecording() async -> String? {
        guard configuration.allowsScreenRecording else {
            return "Recording is switched off in this app."
        }
        guard ScreenPermission.ensure() else {
            return CaptureError.permissionDenied.errorDescription
        }
        recordingProblem = nil
        do {
            recording = try await ScreenRecording.start(
                maximumSeconds: configuration.maximumRecordingSeconds)
            // A reporter who forgets to press stop should not produce a
            // 900 MB attachment: the recording stops itself at the limit
            // and what it captured is kept.
            recordingLimit = Task { [weak self, seconds = configuration.maximumRecordingSeconds] in
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled, let self, self.isRecording else { return }
                await self.stopRecording()
            }
            return nil
        } catch {
            return Self.sentence(for: error)
        }
    }

    /// What went wrong with the last recording, kept on the session rather
    /// than on whichever view pressed stop: on iOS that view is the strip
    /// the sheet collapses to, and it is gone by the time the answer comes
    /// back. The attachments block shows it once the form is back.
    public private(set) var recordingProblem: String?

    @discardableResult
    public func stopRecording() async -> String? {
        guard let recording else { return nil }
        self.recording = nil
        recordingLimit?.cancel()
        recordingLimit = nil
        isWorking = true
        workingMessage = "Getting the recording ready\u{2026}"
        defer { isWorking = false }
        do {
            recordingProblem = admit(try await recording.finish())
        } catch {
            recordingProblem = Self.sentence(for: error)
        }
        if let recordingProblem {
            log.warning("recording not attached: \(recordingProblem)", category: "beacon")
        }
        return recordingProblem
    }

    /// The reporter's sentence for a capture failure, and one place that
    /// unwraps the error for it.
    static func sentence(for error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    public func cancelRecording() async {
        guard let recording else { return }
        self.recording = nil
        recordingLimit?.cancel()
        recordingLimit = nil
        await recording.cancel()
    }

    /// Add a picture or video the reporter picked from their library — on
    /// iOS the screenshots and screen recordings people already know how to
    /// take land there.
    public func addMedia(_ data: Data, type: UTType) async -> String? {
        let produced = await PickedMedia.attachments(data: data, type: type)
        guard !produced.isEmpty else {
            return AcceptedFormats.refusal(for: URL(
                fileURLWithPath: "picked." + (type.preferredFilenameExtension ?? "")))
        }
        return admit(produced)
    }
}
