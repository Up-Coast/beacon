// Every sentence a reporter reads that depends on where reports go.
//
// Some apps' testers sign in to GitHub from the sheet, and for them the
// words GitHub and issue are true and useful. Most apps' reporters have no
// GitHub account and should never need to know what happens to a report
// after it leaves: for them it goes to the team, and that is the whole
// story. Both sets of words live here, side by side, so no screen can name
// GitHub while the next one says "the team", and so one test can read
// every team sentence and check that none of them gives the plumbing away.

import Foundation

/// Whether a reporter may be told how a report is filed.
public enum ReportDestination: Sendable, Equatable {
    /// The reporter signs in to GitHub to send, so naming GitHub, issues
    /// and repositories is honest and necessary.
    case gitHub
    /// Everyone else. The report goes to the team; nothing on screen says
    /// how it gets there or what it becomes.
    case team
}

/// A reporter with no account. The app has nobody signed in, or does not
/// want to send who it is, and the report still goes.
extension Reporter {
    /// The prefix every anonymous account id starts with, so anything that
    /// reads a report can tell an anonymous one apart without a new field.
    public static let anonymousPrefix = "anonymous-"

    /// A reporter known only by a random id made for this app on this
    /// device. It carries no name, no email and nothing the device already
    /// knows about the person; it exists so two reports from one install
    /// can be told apart, and so a relay can rate-limit one install.
    public static func anonymous(deviceID: String = AnonymousDeviceID.current()) -> Reporter {
        Reporter(accountID: anonymousPrefix + deviceID)
    }

    /// True for a reporter made with `anonymous(deviceID:)`.
    public var isAnonymous: Bool { accountID.hasPrefix(Self.anonymousPrefix) }
}

/// The random id behind an anonymous reporter: made once, the first time
/// it is asked for, and kept in the app's own defaults. Deleting the app
/// forgets it, which is the point.
public enum AnonymousDeviceID {
    public static let defaultsKey = "beacon.anonymous-device-id"

    public static func current(defaults: UserDefaults = .standard) -> String {
        if let stored = defaults.string(forKey: defaultsKey), !stored.isEmpty { return stored }
        let made = UUID().uuidString.lowercased()
        defaults.set(made, forKey: defaultsKey)
        return made
    }
}

/// The words for one destination.
public struct ReporterWords: Sendable, Equatable {
    public var destination: ReportDestination
    /// Who the report goes to, as the reporter reads it.
    public var teamName: String

    public init(destination: ReportDestination, teamName: String = "the team") {
        self.destination = destination
        self.teamName = teamName
    }

    var isGitHub: Bool { destination == .gitHub }

    // MARK: The first screen

    /// Where Beacon lives, linked from the first screen.
    public static let beaconHome = URL(string: "https://github.com/Up-Coast/beacon")!

    /// The address shown at the end of the intro line, linked to `beaconHome`.
    public static let beaconHomeShown = "github.com/Up-Coast/beacon"

    /// The line at the top of the first screen, before the reporter reads
    /// anything else: what tool this is and where to get it.
    public var introLine: String {
        "We use Up Coast\u{2019}s free tool, Beacon, for your feedback and suggestions. "
            + "Get it here: \(Self.beaconHomeShown)"
    }

    /// The same line with the address as a link to `beaconHome`.
    public var introText: AttributedString {
        var text = AttributedString(introLine)
        if let range = text.range(of: Self.beaconHomeShown) {
            text[range].link = Self.beaconHome
        }
        return text
    }

    // MARK: The review screen

    /// The "From" line, so an anonymous reporter is not shown a random id
    /// as if it were their name.
    public func from(_ reporter: Reporter?) -> String {
        guard let reporter else { return "\u{2014}" }
        guard reporter.isAnonymous else { return reporter.accountID }
        let given = [reporter.displayName, reporter.contact].compactMap { $0 }
        return given.isEmpty ? "You, without your name" : given.joined(separator: ", ")
    }

    // MARK: Who it is from

    /// The checkbox that shows the name and email fields. Unchecked, and
    /// with no signed-in account, the report goes anonymously.
    public var contactCheckbox: String { "You can contact me for more information" }

    /// The line above the name and email fields.
    public var identityLabel: String {
        "We remember these on this device, so you only type them once."
    }

    public var nameLabel: String { "Name" }
    public var emailLabel: String { "Email" }
    public var forgetButton: String { "Forget them" }

    /// Said plainly when the app has someone signed in: the report is not
    /// anonymous, and the sheet must not let it seem so.
    public func signedInNote(accountID: String) -> String {
        "You're signed in as \(accountID), so the team will see that this report came from that account."
    }

    /// On the builder's own development build only.
    public var holdForBuilderToggle: String { "Hold this, don't build yet" }
    public var builderReportNote: String {
        "This is your own build, so this report is approved work and gets built straight away. "
            + "Check the box to hold it until you say."
    }

    /// Said when nobody is signed in and the box is unchecked.
    public var anonymousNote: String {
        "This report goes without your name or email."
    }

    /// Whether the sheet asks how to reach the reporter. A GitHub account
    /// already is a way to reach someone; everywhere else it is optional.
    public var asksForContact: Bool { !isGitHub }

    // MARK: After sending

    /// The receipt for a report that reached the team.
    public var sentToTeam: String {
        "Sent to \(teamName). Thank you. If you get in touch about it, quote the reference below."
    }

    /// What a service that delivers reports says when it turns one away
    /// without saying why.
    public var deliveryRefused: String {
        "The report couldn't be delivered just now."
    }

    /// Why a delivery was turned away, from its status alone. The team
    /// route shows only these, never the service's own message.
    public func refusal(status: Int) -> String {
        switch status {
        case 413: "The report is too large to send. Removing the largest attachment usually does it."
        case 429: "A lot of reports have come from here just now. Please try again in a little while."
        default: deliveryRefused
        }
    }

    /// Why the team couldn't be reached, in place of the system's own
    /// message, which can name the address it tried.
    public var notReachable: String { "\(teamName) couldn't be reached" }

    /// The first sentence of a receipt when the primary way of sending
    /// failed and the report was saved instead.
    public var couldNotReach: String {
        "We couldn't reach \(isGitHub ? "GitHub" : teamName) just now, so your report "
            + "is saved on \(PlatformWording.thisDevice) instead. "
    }

    /// The link the receipt may open. On the team route a filed report is
    /// never linked: the reporter can't open it, and it would show them
    /// where it went. A folder on the device is still shown.
    public func link(for receipt: SubmissionReceipt?) -> URL? {
        guard let url = receipt?.url else { return nil }
        return isGitHub || url.isFileURL ? url : nil
    }

    public var openLinkButton: String { "Open the issue" }

    // MARK: Nobody to send as

    public var noReporterTitle: String { "You'll need to be signed in first" }

    public var noReporterSubtitle: String {
        "Reports aren't anonymous \u{2014} they go out with your account so we can come "
            + "back to you about them. Sign in and the report button will work."
    }

    // MARK: The privacy notice

    /// The notice this reporter reads, with the organisation named.
    public func notice(for reporter: Reporter?, organizationName: String) -> ConsentNotice {
        let notice: ConsentNotice = switch (destination, reporter?.isAnonymous == true) {
        case (.gitHub, _): .current
        case (.team, false): .team
        case (.team, true): .teamAnonymous
        }
        return notice.naming(organizationName)
    }

    // MARK: For the guard

    /// Every sentence above that a reporter can read, for the test that
    /// checks the team route never names GitHub. Add new sentences here.
    /// The intro line is left out on purpose: its link says where to get
    /// Beacon, not where the report goes.
    public func everySentence(organizationName: String = "the Harbour team") -> [String] {
        var sentences = [
            from(.anonymous(deviceID: "test")), sentToTeam,
            contactCheckbox, identityLabel, nameLabel, emailLabel, forgetButton,
            signedInNote(accountID: "sam"), anonymousNote, holdForBuilderToggle, builderReportNote,
            deliveryRefused, couldNotReach, noReporterTitle, noReporterSubtitle, notReachable,
            refusal(status: 413), refusal(status: 429),
        ]
        for reporter in [Reporter(accountID: "sam"), Reporter.anonymous(deviceID: "test")] {
            let notice = notice(for: reporter, organizationName: organizationName)
            sentences += [notice.headline, notice.acceptButton] + notice.points
        }
        return sentences
    }
}
