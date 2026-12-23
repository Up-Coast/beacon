// The one-screen feedback form: a text box and Send.
//
// For an app that wants its users to be able to say something without the
// report flow. There is no kind to pick, nothing to attach and no review
// step. The message goes the way a report does, through the host's
// transport, so it is redacted, saved before it is sent, and filed as
// feedback.

import SwiftUI
import BeaconCore

public struct BeaconFeedbackForm: View {
    @State private var session: FeedbackSession
    @State private var message = ""
    @FocusState private var writing: Bool
    @Environment(\.dismiss) private var dismiss

    public init(configuration: BeaconConfiguration) {
        _session = State(initialValue: FeedbackSession(configuration: configuration))
    }

    public var body: some View {
        NavigationStack {
            content
                .navigationTitle("Send feedback")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(isSent ? "Done" : "Cancel") { dismiss() }
                    }
                    if !isSent, session.step != .noReporter {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Send") { Task { await session.sendFeedback(message) } }
                                .disabled(isBlank || session.isWorking)
                        }
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 520, minHeight: 360, idealHeight: 420)
        #endif
        .overlay { if session.isWorking { WorkingOverlay(message: session.workingMessage) } }
        .interactiveDismissDisabled(session.isWorking)
    }

    /// True once the message has reached the people it is for.
    private var isSent: Bool { session.step == .done && session.receipt?.isFiled == true }

    private var isBlank: Bool {
        message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private var content: some View {
        if session.step == .noReporter {
            NoReporterView(words: session.words)
        } else if isSent {
            StepScaffold(title: "Sent. Thank you.", subtitle: "Your feedback is on its way to "
                            + "\(session.configuration.organizationName).") {
                EmptyView()
            }
        } else {
            form
        }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $message)
                    .focused($writing)
                    .frame(minHeight: 180)
                    .padding(8)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
                    .accessibilityLabel("Your feedback")
                if session.step == .done {
                    // Sending failed. The message stays in the box, so pressing Send tries again.
                    Label("Your feedback could not be sent. Check your connection and press Send again.",
                          systemImage: "exclamationmark.triangle")
                        .font(.subheadline).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let issue = session.blockingIssues.first {
                    Text(issue.message)
                        .font(.subheadline).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(FeedbackFormNotice.text(organization: session.configuration.organizationName))
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .onAppear { writing = true }
    }
}
