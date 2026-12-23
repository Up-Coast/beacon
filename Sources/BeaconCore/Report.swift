// What a reporter is actually filing. Three kinds, one envelope.
//
// The envelope (`FeedbackReport`) carries everything that is true of any
// report: who filed it, which app and build, what they attached, and what
// the machine collected. The kind-specific body sits inside it, so every
// later stage — the completeness check, the markdown, the labels, the
// transport — works on one shape.

import Foundation

/// The four things a person can file.
public enum FeedbackKind: String, Codable, Sendable, CaseIterable {
    case bug
    case featureRequest = "feature-request"
    case changeRequest = "change-request"
    case feedback
    /// A document the reporter already wrote. Triage reads it and files
    /// each item in it as its own report.
    case feedbackDocument = "feedback-document"

    /// The word the reporter sees.
    public var title: String {
        switch self {
        case .bug: "Something's broken"
        case .featureRequest: "Something's missing"
        case .changeRequest: "Change request"
        case .feedback: "Something else"
        case .feedbackDocument: "I have a feedback document"
        }
    }

    /// The sentence under the title on the picker.
    public var blurb: String {
        switch self {
        case .bug: "The app did something you didn't expect, or stopped working."
        case .featureRequest: "You want the app to do something it doesn't do yet \u{2014} or you have an idea."
        case .changeRequest: "You'd like something to work or look differently."
        case .feedback: "Anything else you want to tell us."
        case .feedbackDocument:
            "You've already written your feedback somewhere: notes, a review, a list. "
                + "Add it as it is, in any layout, and we'll split it into separate items."
        }
    }
}

/// How much this is costing the person who filed it. The reporter answers
/// this in their own terms — they are not asked to guess at severity, which
/// is an engineering judgement and gets set during triage instead.
public enum Impact: String, Codable, Sendable, CaseIterable {
    case blocked = "blocked"
    case slowed = "slowed"
    case irritating = "irritating"
    case noticed = "noticed"

    /// The answer as the reporter reads it on the form.
    public var question: String {
        switch self {
        case .blocked: "I can't do what I came to do"
        case .slowed: "I found a way around it, but it costs me time"
        case .irritating: "It bothers me, but I can keep working"
        case .noticed: "I noticed it — it doesn't really affect me"
        }
    }

    /// Ordering for triage: 0 is worst.
    public var rank: Int {
        switch self {
        case .blocked: 0
        case .slowed: 1
        case .irritating: 2
        case .noticed: 3
        }
    }
}

/// Set during triage, never by the reporter. Kept here because the label
/// vocabulary has to be one list that both halves of the system agree on.
public enum Severity: String, Codable, Sendable, CaseIterable {
    case critical, high, medium, low
}

/// Who filed it: a signed-in account, or `Reporter.anonymous(deviceID:)`
/// for an app whose reporters have none. The privacy notice says which
/// (see `ConsentNotice`).
public struct Reporter: Codable, Sendable, Equatable {
    /// The account identifier the host app already knows — an email, a
    /// username, whatever the host uses — or an anonymous install's id.
    public var accountID: String
    /// Shown on the issue so a human reading it knows who to thank.
    public var displayName: String?
    /// Where to reach them, when that isn't the account id itself. The
    /// sheet's optional "how can we reach you?" answer lands here.
    public var contact: String?

    public init(accountID: String, displayName: String? = nil, contact: String? = nil) {
        self.accountID = accountID
        self.displayName = displayName
        self.contact = contact
    }
}

/// A bug, as the person filing it describes it. All three of the required
/// fields are required for a real reason: without them nobody — human or
/// agent — can tell whether the thing that happened was wrong.
public struct BugBody: Codable, Sendable, Equatable {
    /// What actually happened.
    public var whatHappened: String
    /// What they expected instead. This one does double duty: it is also
    /// how the system finds out where the product is explaining itself
    /// badly (see the Confusing to users flag in the triage policy).
    public var expected: String
    /// The steps, in order, that get you there. Blank rows are dropped.
    public var steps: [String]
    /// Whether they can make it happen again on demand. An agent is not
    /// allowed to work on what it cannot reproduce, so this is the single
    /// most valuable answer on the form after the steps themselves.
    public var reproducibility: Reproducibility

    public init(whatHappened: String = "", expected: String = "",
                steps: [String] = [], reproducibility: Reproducibility = .unknown) {
        self.whatHappened = whatHappened
        self.expected = expected
        self.steps = steps
        self.reproducibility = reproducibility
    }

    /// The steps with blank rows dropped and whitespace trimmed — what
    /// actually files, and what a reproduction attempt replays.
    public var cleanSteps: [String] {
        steps.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

public enum Reproducibility: String, Codable, Sendable, CaseIterable {
    case everyTime = "every-time"
    case sometimes
    case once
    case unknown

    public var question: String {
        switch self {
        case .everyTime: "Every time I follow those steps"
        case .sometimes: "Sometimes — it doesn't always happen"
        case .once: "It happened once and I haven't seen it since"
        case .unknown: "I haven't tried to make it happen again"
        }
    }
}

/// A feature request. It either attaches to something that already exists
/// in the app — which is what makes it actionable — or it is honestly
/// marked as something new.
public struct FeatureBody: Codable, Sendable, Equatable {
    /// What they want to be able to do, in their words.
    public var whatIWant: String
    /// Why — the problem behind the request. Optional, but it is what lets
    /// triage propose something better than the literal ask.
    public var why: String
    /// The part of the app this belongs to, chosen from the real index.
    /// Nil means "this is something new" and is a legitimate answer.
    public var areaID: String?
    /// Set when the reporter picked "something new" rather than leaving
    /// the picker untouched — the two are different signals.
    public var isNewArea: Bool
    /// The reporter's own idea for how it could work. Optional, never
    /// blocks a send, and kept apart from the request so triage can weigh
    /// the need and the suggestion separately.
    public var idea: String

    public init(whatIWant: String = "", why: String = "",
                areaID: String? = nil, isNewArea: Bool = false, idea: String = "") {
        self.whatIWant = whatIWant
        self.why = why
        self.areaID = areaID
        self.isNewArea = isNewArea
        self.idea = idea
    }

    private enum CodingKeys: String, CodingKey {
        case whatIWant, why, areaID, isNewArea, idea
    }

    /// Reports saved before ideas existed have no `idea`; they decode with
    /// an empty one.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        whatIWant = try c.decode(String.self, forKey: .whatIWant)
        why = try c.decode(String.self, forKey: .why)
        areaID = try c.decodeIfPresent(String.self, forKey: .areaID)
        isNewArea = try c.decode(Bool.self, forKey: .isNewArea)
        idea = try c.decodeIfPresent(String.self, forKey: .idea) ?? ""
    }
}

/// A change request: something that works today, which the reporter would
/// like done another way. It differs from a feature request in that the
/// thing already exists, so it carries what they would have instead.
public struct ChangeBody: Codable, Sendable, Equatable {
    /// What they would like changed, in their words.
    public var whatToChange: String
    /// What they would like in its place.
    public var instead: String
    /// Why it matters to them. Optional.
    public var why: String

    public init(whatToChange: String = "", instead: String = "", why: String = "") {
        self.whatToChange = whatToChange
        self.instead = instead
        self.why = why
    }
}

/// Everything else — praise, confusion, a question, a note.
public struct FeedbackBody: Codable, Sendable, Equatable {
    public var message: String
    public var areaID: String?

    public init(message: String = "", areaID: String? = nil) {
        self.message = message
        self.areaID = areaID
    }
}

/// A feedback document: the file is the report. Only the note is typed.
public struct DocumentBody: Codable, Sendable, Equatable {
    /// Anything the reporter wants said before the document is read.
    public var note: String

    public init(note: String = "") {
        self.note = note
    }
}

/// The kind-specific half of a report.
public enum ReportBody: Codable, Sendable, Equatable {
    case bug(BugBody)
    case feature(FeatureBody)
    case change(ChangeBody)
    case feedback(FeedbackBody)
    case document(DocumentBody)

    public var kind: FeedbackKind {
        switch self {
        case .bug: .bug
        case .feature: .featureRequest
        case .change: .changeRequest
        case .feedback: .feedback
        case .document: .feedbackDocument
        }
    }
}

/// One finished report, ready to be checked, rendered and sent.
/// A report the app's builder filed from a development build: already
/// approved work, built at once unless they said to hold it.
public enum BuilderReport: String, Codable, Sendable, Equatable {
    /// Build it now. Triage never waits on the builder for it.
    case buildNow
    /// "Hold this, don't build yet": it waits for the builder.
    case hold
}

public struct FeedbackReport: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// When the reporter started the session, not when they hit send —
    /// the gap between the two is itself useful during triage.
    public var startedAt: Date
    public var reporter: Reporter
    /// A one-line summary. Left blank, the renderer derives one.
    public var title: String
    public var body: ReportBody
    /// How much it affects them, as they answered. Nil when they were not
    /// asked (the one-screen feedback form): the issue then states none.
    public var impact: Impact?
    /// The part of the app, from the index. Bugs get this from where they
    /// said they saw it; features from the picker.
    public var areaID: String?
    /// Files the reporter chose to attach, plus anything the capture
    /// surfaces produced (screenshots, recordings).
    public var attachments: [Attachment]
    /// What the machine collected without being asked.
    public var context: ReportContext
    /// The exact consent wording the reporter accepted, recorded with the
    /// report so there is never a question about what they were told.
    public var consentVersion: String
    /// What the on-device pass made of it, when there was one. Recorded so
    /// a report nothing reviewed can be told apart from one that was
    /// reviewed and came back clean.
    public var review: CompletenessReview?
    /// Set when the builder filed it from a development build. Nil for
    /// every TestFlight and App Store report.
    public var fromBuilder: BuilderReport?

    public init(id: UUID = UUID(),
                startedAt: Date = Date(),
                reporter: Reporter,
                title: String = "",
                body: ReportBody,
                impact: Impact? = .slowed,
                areaID: String? = nil,
                attachments: [Attachment] = [],
                context: ReportContext = ReportContext(),
                consentVersion: String = ConsentNotice.current.version,
                review: CompletenessReview? = nil,
                fromBuilder: BuilderReport? = nil) {
        self.id = id
        self.startedAt = startedAt
        self.reporter = reporter
        self.title = title
        self.body = body
        self.impact = impact
        self.areaID = areaID
        self.attachments = attachments
        self.context = context
        self.consentVersion = consentVersion
        self.review = review
        self.fromBuilder = fromBuilder
    }

    public var kind: FeedbackKind { body.kind }

    /// A short reference a person can say out loud — it goes in the issue
    /// title and on the confirmation screen so the reporter can find their
    /// own report again.
    public var reference: String {
        "BN-" + id.uuidString.prefix(6).uppercased()
    }
}
