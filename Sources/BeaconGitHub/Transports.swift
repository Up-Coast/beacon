// The three ways a report reaches GitHub, and when to pick each.
//
// This is the one decision every adopting app has to make, so all three
// are shipped and the trade-offs are written down here rather than left in
// somebody's head.
//
//   GitHubIssueTransport — the reporter signs in with their own GitHub
//   account, once, and reports post as them. No server, no secret in the
//   app, and the issue carries a real author. Needs every tester to have a
//   GitHub account with access to the repository, which is exactly true of
//   an internal team and false of a public beta.
//
//   RelayTransport — the app posts to a small endpoint you run, which
//   holds the GitHub credential and files on everyone's behalf. Reporters
//   need no account and never see the word GitHub: to them the report
//   goes to the team. Costs you one service to deploy and keep alive; a
//   reference one is in Relay/supabase-edge.
//
//   LocalBundleTransport — the report is written to a folder and the
//   reporter is shown where. Nothing is sent. Always works, needs nothing,
//   and somebody has to carry the last step by hand.
//
// A host can also chain them: try the first, fall back to the last, and
// nobody ever loses a report because a network was down. That is what
// FallbackTransport does, and it is the recommended default.

import Foundation
import BeaconCore

// MARK: - Direct to GitHub

public struct GitHubIssueTransport: ReportTransport {
    public var client: GitHubClient
    /// Where the repository can be browsed, for the receipt's link.
    public var repositoryDescription: String

    public init(client: GitHubClient) {
        self.client = client
        self.repositoryDescription = "\(client.owner)/\(client.repository)"
    }

    public var destinationDescription: String {
        "an issue on \(repositoryDescription)"
    }

    public var destination: ReportDestination { .gitHub }

    /// GitHub's API cannot attach a file to an issue, and Beacon never
    /// commits files to a branch for it. A phone sending straight to GitHub
    /// has no way into the board's file store either, so this route sends
    /// the words and says in the issue which files stayed on the device.
    /// An app whose reporters attach files uses the relay (`RelayTransport`),
    /// which holds them until the pickup moves them to the board.
    public func submit(_ submission: ReportSubmission) async throws -> SubmissionReceipt {
        var body = submission.issue.body
        let hasFiles = !submission.attachments.isEmpty
        if hasFiles { body += Self.attachmentsKeptNote }

        let issue = try await client.createIssue(
            title: submission.issue.title,
            body: body,
            labels: submission.issue.labels)

        var summary = "Filed as issue #\(issue.number) on \(repositoryDescription). "
            + "Anyone on the team can read it, and we may come back to you about it."
        if hasFiles {
            summary += " Your attachments couldn't go with it, because sending straight to GitHub "
                + "can't carry files. They're saved on \(PlatformWording.thisDevice)."
        }
        return SubmissionReceipt(
            summary: summary,
            issueNumber: issue.number,
            url: issue.url,
            isFiled: true)
    }

    static let attachmentsKeptNote = """

        > [!NOTE]
        > The reporter attached files, but this route cannot carry files, so none are on the \
        board report. The files are kept on the reporter's device; the names are listed above.

        """
}

// MARK: - Direct to GitHub, as whoever is signed in

/// The direct transport for an app whose reporters sign in from inside it.
/// The token is read when a report is sent rather than when the app
/// launches, so someone who signs in halfway through a session can send
/// straight away, and a token GitHub has revoked is forgotten so the next
/// report asks them to sign in again.
public struct SignedInGitHubIssueTransport: ReportTransport {
    public var owner: String
    public var repository: String
    public var account: GitHubAccount

    public init(owner: String, repository: String, account: GitHubAccount) {
        self.owner = owner
        self.repository = repository
        self.account = account
    }

    public var destinationDescription: String {
        "an issue on \(owner)/\(repository)"
    }

    public var destination: ReportDestination { .gitHub }

    public func submit(_ submission: ReportSubmission) async throws -> SubmissionReceipt {
        guard let token = account.token else {
            throw TransportError.notConfigured("nobody is signed in to GitHub")
        }
        let transport = GitHubIssueTransport(
            client: GitHubClient(owner: owner, repository: repository, token: token))
        do {
            return try await transport.submit(submission)
        } catch TransportError.rejected(status: 401, let detail) {
            account.signOut()
            throw TransportError.rejected(status: 401, detail: detail)
        }
    }
}

// MARK: - Through a relay you run

public struct RelayTransport: ReportTransport {
    /// The endpoint that holds the GitHub credential and files on behalf
    /// of everyone.
    public var endpoint: URL
    /// A shared value the relay checks so it isn't an open issue-filing
    /// hole on the internet. This is NOT a GitHub credential and cannot
    /// file anything by itself — the difference matters, because this one
    /// does ship inside the app.
    public var appToken: String?
    /// Who the reporter is told the report goes to.
    public var destinationName: String
    /// The most base64 the attachments may come to. The reference relay
    /// accepts 30 MiB, so a report over it is refused here, before upload.
    public var maximumEncodedBytes: Int

    public static let defaultMaximumEncodedBytes = 30 * 1024 * 1024

    public init(endpoint: URL, appToken: String? = nil,
                destinationName: String = "the team",
                maximumEncodedBytes: Int = RelayTransport.defaultMaximumEncodedBytes) {
        self.endpoint = endpoint
        self.appToken = appToken
        self.destinationName = destinationName
        self.maximumEncodedBytes = maximumEncodedBytes
    }

    /// The team, and nothing about how: the reporter has no account
    /// wherever the report ends up, and has no need to know where that is.
    public var destinationDescription: String { destinationName }

    var words: ReporterWords { ReporterWords(destination: .team, teamName: destinationName) }

    public func submit(_ submission: ReportSubmission) async throws -> SubmissionReceipt {
        let request = try request(for: submission)
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            // The system's message can name the address it tried.
            throw TransportError.network(words.notReachable)
        }
        return try receipt(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
    }

    /// The request, built apart from sending it so the payload can be
    /// checked without a network.
    func request(for submission: ReportSubmission) throws -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let appToken { request.setValue("Bearer \(appToken)", forHTTPHeaderField: "Authorization") }

        // base64 adds a third again, and a request that dies at the far end
        // after a long upload is the worst way to tell somebody their
        // report is too big. Check it here, with the real encoded size.
        let encodedBytes = submission.attachments.reduce(0) { $0 + ($1.byteCount * 4 + 2) / 3 }
        let limit = maximumEncodedBytes
        guard encodedBytes <= limit else {
            throw TransportError.tooLarge(bytes: encodedBytes, limit: limit)
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload(for: submission))
        return request
    }

    /// What the relay receives. `app` is the bundle identifier, so one
    /// relay can serve several apps and file each into its own place.
    func payload(for submission: ReportSubmission) -> [String: Any] {
        let reporter = submission.report.reporter
        var payload: [String: Any] = [
            "title": submission.issue.title,
            "body": submission.issue.body,
            "labels": submission.issue.labels,
            "reference": submission.report.reference,
            "account": reporter.accountID,
            "anonymous": reporter.isAnonymous,
            "app": submission.report.context.app.bundleIdentifier,
            "attachments": submission.attachments.map {
                ["filename": $0.filename, "base64": $0.data.base64EncodedString()]
            },
        ]
        if let contact = reporter.contact?.trimmingCharacters(in: .whitespacesAndNewlines),
           !contact.isEmpty {
            payload["contact"] = contact
        }
        return payload
    }

    /// The relay's answer, as a receipt. The issue number and link are
    /// kept on the receipt for the saved copy, and never shown: the
    /// reporter can't open them, and they would say where the report went.
    func receipt(status: Int, data: Data) throws -> SubmissionReceipt {
        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(status) else {
            // The relay's own message is not shown: it is written by
            // whoever runs the relay, and could say anything.
            throw TransportError.rejected(status: status, detail: words.refusal(status: status))
        }
        return SubmissionReceipt(
            summary: words.sentToTeam,
            issueNumber: parsed["issue_number"] as? Int,
            url: (parsed["html_url"] as? String).flatMap(URL.init(string:)),
            isFiled: true)
    }
}

// MARK: - Saved on this machine

public struct LocalBundleTransport: ReportTransport {
    /// Where the archive already wrote the report. Passed in rather than
    /// re-derived so the receipt points at the actual folder.
    public var folderProvider: @Sendable () -> URL?
    /// How the reporter is told to hand it over.
    public var handoverInstruction: String

    public init(folderProvider: @escaping @Sendable () -> URL?,
                handoverInstruction: String = "Send the folder to the team and we'll take it from there.") {
        self.folderProvider = folderProvider
        self.handoverInstruction = handoverInstruction
    }

    public var destinationDescription: String { "a folder on \(PlatformWording.thisDevice)" }

    public func submit(_ submission: ReportSubmission) async throws -> SubmissionReceipt {
        let folder = folderProvider()
        return SubmissionReceipt(
            summary: "Your report is saved on \(PlatformWording.thisDevice). \(handoverInstruction)",
            issueNumber: nil,
            url: folder,
            // Deliberately false: nothing was filed. Saying "sent" here
            // would leave somebody believing a report is on its way when
            // it is sitting in a folder.
            isFiled: false)
    }
}

// MARK: - Try one, fall back to the other

public struct FallbackTransport: ReportTransport {
    public var primary: any ReportTransport
    public var fallback: any ReportTransport
    /// Told what went wrong, so a host can log it or show it.
    public var onFallback: (@Sendable (any Error) -> Void)?

    public init(primary: any ReportTransport, fallback: any ReportTransport,
                onFallback: (@Sendable (any Error) -> Void)? = nil) {
        self.primary = primary
        self.fallback = fallback
        self.onFallback = onFallback
    }

    public var destinationDescription: String { primary.destinationDescription }

    public var destination: ReportDestination { primary.destination }

    public func submit(_ submission: ReportSubmission) async throws -> SubmissionReceipt {
        do {
            return try await primary.submit(submission)
        } catch {
            onFallback?(error)
            var receipt = try await fallback.submit(submission)
            let words = ReporterWords(destination: destination,
                                      teamName: primary.destinationDescription)
            receipt.summary = words.couldNotReach + receipt.summary
            return receipt
        }
    }
}
