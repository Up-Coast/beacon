// The one thing a host app fills in.
//
// Everything Beacon needs to know about its host arrives here, and nothing
// arrives any other way. That is what keeps the promise on the tin: Beacon
// has no idea what app it is inside, so the same build drops into any of
// them. Every field that can have a sensible default has one; the four
// that cannot — who the app is, who is reporting, who to name in the
// privacy notice, and where reports go — are required, because guessing
// any of them would produce a report nobody can act on.

import Foundation

/// A folder Beacon may list the shape of. Names and structure only.
public struct FileTreeRoot: Sendable, Equatable {
    /// What this folder is, in the reporter's words.
    public var label: String
    public var url: URL
    /// How deep to walk. Deep enough to see the layout, shallow enough
    /// that a report doesn't become a directory dump.
    public var maximumDepth: Int
    /// A hard stop on how many entries are listed. Hit it and the snapshot
    /// says so instead of pretending it saw everything.
    public var maximumEntries: Int
    /// Folder names skipped wholesale — build output and package caches
    /// say nothing about a bug and drown everything that does.
    public var skippedDirectoryNames: Set<String>

    public init(label: String, url: URL, maximumDepth: Int = 4,
                maximumEntries: Int = 800,
                skippedDirectoryNames: Set<String> = FileTreeRoot.defaultSkips) {
        self.label = label
        self.url = url
        self.maximumDepth = maximumDepth
        self.maximumEntries = maximumEntries
        self.skippedDirectoryNames = skippedDirectoryNames
    }

    public static let defaultSkips: Set<String> = [
        ".git", ".build", "build", "DerivedData", "node_modules", ".venv",
        "venv", "__pycache__", ".next", "dist", "Pods", ".gradle",
        ".swiftpm", "Carthage", ".DS_Store", ".cache",
    ]
}

public struct BeaconConfiguration: Sendable {
    /// Which app and build this is. Without it a report can't be told
    /// apart from one filed against a version fixed three weeks ago.
    public var app: AppIdentity

    /// Named in the privacy notice, so it says who can read the report
    /// rather than "the team".
    public var organizationName: String

    /// Who is reporting. Return `Reporter.anonymous()` when the app has no
    /// accounts, so anyone can report. Returning nil means a sign-in is
    /// required and nobody has one: Beacon then says so and stops.
    public var currentReporter: @Sendable () -> Reporter?

    /// Where reports go.
    public var transport: any ReportTransport

    /// The app map. Nil is allowed and honest: the pickers then offer only
    /// "not sure" and "something new", and the adoption docs say to run
    /// beacon-index.
    public var index: BeaconIndex?

    /// The host's settings, as it wants them described. Anything secret
    /// should be handed in with `isRedacted: true` rather than left out —
    /// knowing a key is set is often the whole answer.
    public var settings: @Sendable () -> [SettingEntry]

    /// Anything else the host wants on the report.
    public var hostNotes: @Sendable () -> [SettingEntry]

    /// Folders whose shape may be listed.
    public var fileTreeRoots: [FileTreeRoot]

    /// Strings the host knows are secret, for the final sweep. Read these
    /// from the keychain at call time rather than holding them.
    public var hostSecrets: @Sendable () -> [String]

    /// How many log lines ride along.
    public var logTailLineCount: Int

    /// Whether the recording button is offered. Off is a legitimate
    /// setting for an app that shows other people's private data.
    public var allowsScreenRecording: Bool

    /// The longest recording Beacon will make. A reporter who forgets to
    /// stop should not produce a 900 MB attachment.
    public var maximumRecordingSeconds: Int

    /// Where consent is remembered.
    public var consentStore: any ConsentStoring

    /// Where an anonymous reporter's name and email are remembered, so they
    /// are asked once. Ignored when the host supplies a reporter with an
    /// identity of its own.
    public var identityStore: any ReporterIdentityStoring

    /// Whether Beacon shows its floating report button above the app's
    /// windows. On by default on macOS, because a report button buried in
    /// Settings is a button nobody presses. Off by default on iOS, where a
    /// shake opens the sheet instead. Turn it on or off for either.
    public var showsFloatingButton: Bool

    /// The floating button's default: on for macOS, off for iOS.
    public static let defaultShowsFloatingButton: Bool = {
        #if os(iOS)
        false
        #else
        true
        #endif
    }()

    /// Shake to report's default: on for iOS. A Mac has nothing to shake.
    public static let defaultOpensReportOnShake: Bool = {
        #if os(iOS)
        true
        #else
        false
        #endif
    }()

    /// How many points higher than its usual spot the floating button sits,
    /// so it clears a bar along the bottom of the app's window or screen
    /// (a status bar, a tab bar). 0 keeps the usual spot.
    public var floatingButtonBottomOffset: Double

    /// Where reports are kept on disk — always written before sending, so
    /// a failed send never loses someone's work.
    public var reportArchiveDirectory: URL

    /// Sending sealed details privately, away from GitHub. Nil, the default,
    /// means nothing is ever sent this way: a developer turns it on, because
    /// it sends without the person pressing anything. See `PrivateDelivery`.
    public var privateDelivery: PrivateDelivery?

    /// Whether shaking the phone opens the report sheet. On by default on
    /// iOS, and the walkthrough then says to shake. Ignored on macOS.
    public var opensReportOnShake: Bool

    /// Whether a report the builder files from a development build is marked
    /// `todo`, which triage builds at once without waiting on the
    /// builder. On by default. Off, a builder's report is triaged like any
    /// tester's, and the sheet does not offer "Hold this, don't build yet".
    public var buildsBuilderReportsImmediately: Bool

    /// The Developer menu: which builds offer it and what is in it. See
    /// `BeaconDeveloperMenu`.
    public var developerMenu: DeveloperMenuConfiguration

    /// Where feedback email goes. Set it to offer `.beaconFeedbackSheet(isPresented:)`, which opens a draft
    /// to this address in the person's own mail. Nil when the app does not take feedback by email.
    public var feedbackEmailAddress: String?

    public init(app: AppIdentity,
                organizationName: String,
                currentReporter: @escaping @Sendable () -> Reporter?,
                transport: any ReportTransport,
                index: BeaconIndex? = nil,
                settings: @escaping @Sendable () -> [SettingEntry] = { [] },
                hostNotes: @escaping @Sendable () -> [SettingEntry] = { [] },
                fileTreeRoots: [FileTreeRoot] = [],
                hostSecrets: @escaping @Sendable () -> [String] = { [] },
                logTailLineCount: Int = 400,
                allowsScreenRecording: Bool = true,
                maximumRecordingSeconds: Int = 180,
                consentStore: any ConsentStoring = UserDefaultsConsentStore(),
                identityStore: any ReporterIdentityStoring = UserDefaultsReporterIdentityStore(),
                reportArchiveDirectory: URL? = nil,
                showsFloatingButton: Bool = BeaconConfiguration.defaultShowsFloatingButton,
                floatingButtonBottomOffset: Double = 0,
                privateDelivery: PrivateDelivery? = nil,
                opensReportOnShake: Bool = BeaconConfiguration.defaultOpensReportOnShake,
                buildsBuilderReportsImmediately: Bool = true,
                developerMenu: DeveloperMenuConfiguration = DeveloperMenuConfiguration(),
                feedbackEmailAddress: String? = nil) {
        self.app = app
        self.organizationName = organizationName
        self.currentReporter = currentReporter
        self.transport = transport
        self.index = index
        self.settings = settings
        self.hostNotes = hostNotes
        self.fileTreeRoots = fileTreeRoots
        self.hostSecrets = hostSecrets
        self.logTailLineCount = logTailLineCount
        self.allowsScreenRecording = allowsScreenRecording
        self.maximumRecordingSeconds = maximumRecordingSeconds
        self.consentStore = consentStore
        self.identityStore = identityStore
        self.showsFloatingButton = showsFloatingButton
        self.floatingButtonBottomOffset = max(0, floatingButtonBottomOffset)
        self.privateDelivery = privateDelivery
        self.opensReportOnShake = opensReportOnShake
        self.buildsBuilderReportsImmediately = buildsBuilderReportsImmediately
        self.developerMenu = developerMenu
        self.feedbackEmailAddress = feedbackEmailAddress
        self.reportArchiveDirectory = reportArchiveDirectory
            ?? BeaconConfiguration.defaultArchiveDirectory(appName: app.name)
    }

    public static func defaultArchiveDirectory(appName: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent(appName.isEmpty ? "Beacon" : appName,
                                           isDirectory: true)
            .appendingPathComponent("Beacon/reports", isDirectory: true)
    }

    /// The words a reporter reads that depend on where reports go.
    public var reporterWords: ReporterWords {
        ReporterWords(destination: transport.destination)
    }

    /// The privacy notice a signed-in reporter reads, with this host's
    /// organisation named in it.
    public var consentNotice: ConsentNotice {
        consentNotice(for: nil)
    }

    /// The privacy notice this reporter reads: it depends on where reports
    /// go, on whether the reporter is anonymous, and on whether the app sends
    /// details privately, which the notice then says.
    public func consentNotice(for reporter: Reporter?) -> ConsentNotice {
        let notice = reporterWords.notice(for: reporter, organizationName: organizationName)
        return privateDelivery == nil ? notice : notice.withPrivateDelivery().naming(organizationName)
    }

    /// What allows sending privately right now: the notice version the person
    /// accepted, or nil when the developer's named agreement covers it.
    /// Throws `.notEnabled` when private delivery is off, and `.notConsented`
    /// while the person has not accepted the notice that says it happens.
    public func privateDeliveryNoticeVersion() throws -> String? {
        guard let privateDelivery else { throw PrivateDelivery.Failure.notEnabled }
        guard privateDelivery.consent == .beaconNotice else { return nil }
        guard let reporter = currentReporter() else { throw PrivateDelivery.Failure.notConsented }
        let notice = consentNotice(for: reporter)
        guard !consentStore.needsAcceptance(accountID: reporter.accountID, notice: notice)
        else { throw PrivateDelivery.Failure.notConsented }
        return notice.version
    }
}
