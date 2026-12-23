// The email a person sends from an app's Send feedback button.

import Foundation

/// A feedback email, ready for the person to write and send from their own mail account.
///
/// Beacon fills in who it goes to, the subject and one line saying which app, version and device it came
/// from. The person writes the rest and sends it themselves, so nothing leaves the device that they did not
/// see in the draft.
public struct FeedbackEmail: Sendable, Equatable {
    /// The address the email goes to.
    public var recipient: String
    /// The subject line, which names the app.
    public var subject: String
    /// The text the draft opens with: blank lines to write in, then the app and device line.
    public var body: String

    /// A draft addressed to `recipient` for feedback about `app`.
    ///
    /// - Parameters:
    ///   - recipient: The address feedback goes to.
    ///   - app: The app and build the feedback is about.
    ///   - environment: The device it is sent from. Only the model, system and system version are used.
    public init(recipient: String, app: AppIdentity, environment: EnvironmentSnapshot) {
        self.recipient = recipient
        subject = app.name.isEmpty ? "Feedback" : "\(app.name) feedback"
        body = "\n\n\n" + FeedbackEmail.sourceLine(app: app, environment: environment)
    }

    /// The line at the foot of the draft: the app with its version and build, the device and the system.
    /// Parts the host did not supply are left out. The system's own wording, "Version 26.1 (Build 23B85)",
    /// loses its first word so the line reads "iOS 26.1 (Build 23B85)".
    static func sourceLine(app: AppIdentity, environment: EnvironmentSnapshot) -> String {
        let version = app.build.isEmpty ? app.version : "\(app.version) (\(app.build))"
        let systemVersion = environment.osVersion.hasPrefix("Version ")
            ? String(environment.osVersion.dropFirst("Version ".count)) : environment.osVersion
        let system = "\(environment.operatingSystem) \(systemVersion)"
        return ["\(app.name) \(version)", environment.deviceModel, system]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    /// The draft as a `mailto:` link, for a device whose mail is not Apple Mail. Nil when the address
    /// cannot be written into a link.
    public var mailtoURL: URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = recipient
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body),
        ]
        return components.url
    }
}
