// Who a report is from, said plainly, and whether they can be contacted.
//
// Shown on the first screen and again on the form. An app with someone
// signed in says which account the team will see, so nobody thinks the
// report is anonymous. Everyone gets one checkbox, "You can contact me for
// more information", unchecked until they check it. Checked, the name and
// email fields appear, filled in from last time. Unchecked, with nobody
// signed in, the report goes anonymously. GitHub sign-in is offered only
// when the app turned it on by passing a GitHub account.

import SwiftUI
import BeaconCore
import BeaconGitHub

struct IdentityBlock: View {
    @Bindable var session: FeedbackSession
    let gitHubAccount: GitHubAccount?
    @State private var signingIn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let account = session.signedInAccount {
                Label(session.words.signedInNote(accountID: account), systemImage: "person.crop.circle")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if session.offersContactChoice {
                Toggle(session.words.contactCheckbox, isOn: $session.allowsContact)
                    #if os(macOS)
                    .toggleStyle(.checkbox)
                    #endif
                if session.allowsContact {
                    Text(session.words.identityLabel)
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    FieldBlock(label: session.words.nameLabel, hint: nil) {
                        TextField("", text: $session.name).textFieldStyle(.plain)
                    }
                    FieldBlock(label: session.words.emailLabel, hint: nil) {
                        TextField("", text: $session.contact).textFieldStyle(.plain)
                    }
                    if !session.name.isEmpty || !session.contact.isEmpty {
                        Button(session.words.forgetButton) { session.clearIdentity() }
                            .buttonStyle(.bordered)
                    }
                } else if session.signedInAccount == nil {
                    Text(session.words.anonymousNote)
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if session.offersGitHubSignIn(gitHubAccount) {
                Button("Sign in with GitHub instead") { signingIn = true }
                    .buttonStyle(.bordered)
            }
        }
        .sheet(isPresented: $signingIn) {
            if let gitHubAccount {
                GitHubSignInView(account: gitHubAccount) {
                    signingIn = false
                    Task {
                        if let reporter = await gitHubAccount.reporterWithProfile() {
                            session.adoptGitHub(reporter)
                        }
                    }
                }
                .frame(minWidth: 420, minHeight: 320)
            }
        }
    }
}
