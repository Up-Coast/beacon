// Opening a feedback email from the host's own button.

import SwiftUI
import BeaconCore
import BeaconDiagnostics
#if os(iOS)
import MessageUI
#endif

/// Opens the feedback email when `isPresented` turns true.
///
/// Apple Mail's own compose sheet is used where the device has a mail account in it. Otherwise the draft is
/// handed to whichever app opens `mailto:` links. A device with no mail app shows the address to copy.
public struct FeedbackEmailPresenter: ViewModifier {
    @Binding private var isPresented: Bool
    private let configuration: BeaconConfiguration
    @Environment(\.openURL) private var openURL
    @State private var route: Route?

    /// - Parameters:
    ///   - isPresented: Set true by the host's button. Set back to false when the email is sent, handed to
    ///     another mail app, or dismissed.
    ///   - configuration: Supplies the address and the app the email is about.
    public init(isPresented: Binding<Bool>, configuration: BeaconConfiguration) {
        _isPresented = isPresented
        self.configuration = configuration
    }

    /// What the sheet shows.
    enum Route: String, Identifiable {
        case composer, noMailApp
        var id: String { rawValue }
    }

    private var draft: FeedbackEmail? {
        guard let address = configuration.feedbackEmailAddress, !address.isEmpty else { return nil }
        return FeedbackEmail(recipient: address, app: configuration.app,
                             environment: EnvironmentProbe.snapshot())
    }

    public func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, wanted in
                if wanted { open() } else { route = nil }
            }
            .sheet(item: $route, onDismiss: { isPresented = false }) { route in
                sheet(for: route)
            }
    }

    private func open() {
        guard let draft, let link = draft.mailtoURL else {
            route = .noMailApp
            return
        }
        #if os(iOS)
        if MFMailComposeViewController.canSendMail() {
            route = .composer
            return
        }
        #endif
        openURL(link) { accepted in
            if accepted { isPresented = false } else { route = .noMailApp }
        }
    }

    @ViewBuilder
    private func sheet(for route: Route) -> some View {
        switch route {
        case .composer:
            #if os(iOS)
            if let draft {
                MailComposer(draft: draft) { isPresented = false }
                    .ignoresSafeArea()
            }
            #else
            NoMailAppView(address: configuration.feedbackEmailAddress)
            #endif
        case .noMailApp:
            NoMailAppView(address: configuration.feedbackEmailAddress)
        }
    }
}

/// Shown when the device has no app that can write an email: the address, and a button to copy it.
struct NoMailAppView: View {
    let address: String?
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if let address, !address.isEmpty {
                    Text("This device has no email set up. Send your feedback to this address from any email account.")
                    Text(address)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                    Button(copied ? "Copied" : "Copy address") {
                        BeaconClipboard.copy(address)
                        copied = true
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("Feedback by email is not set up in this build.")
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .navigationTitle("Send feedback")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

#if os(iOS)
/// Apple Mail's compose sheet, opened on the draft.
struct MailComposer: UIViewControllerRepresentable {
    let draft: FeedbackEmail
    let onFinish: @MainActor () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let composer = MFMailComposeViewController()
        composer.mailComposeDelegate = context.coordinator
        composer.setToRecipients([draft.recipient])
        composer.setSubject(draft.subject)
        composer.setMessageBody(draft.body, isHTML: false)
        return composer
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    /// Closes the sheet when the person sends, saves or cancels the email.
    @MainActor
    final class Coordinator: NSObject, @preconcurrency MFMailComposeViewControllerDelegate {
        private let onFinish: @MainActor () -> Void

        init(onFinish: @escaping @MainActor () -> Void) {
            self.onFinish = onFinish
        }

        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            onFinish()
        }
    }
}
#endif
