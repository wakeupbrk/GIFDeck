import SwiftUI

struct SharedLibraryIssueView: View {
    let error: String
    var body: some View {
        Form {
            Section {
                Label("This installation can’t share GIFs with Messages", systemImage: "exclamationmark.triangle")
                    .font(.headline)
                Text("Photos permission and App Group access are separate. The app and Messages extension must be signed with access to the same shared library.")
                Text(AppEnvironment.profileGroupExplanation)
            }
            Section("How to restore album setup") {
                Text("Ask your installer or signing provider to enable App Groups for both GIFDeck targets, preserve their matching entitlements, then re-sign and reinstall the whole app including its extension.")
                Text("Changing Photos permission or clearing the cache cannot repair a missing signing entitlement.")
            }
            Section("Diagnostic details") {
                LabeledContent("Required group", value: AppEnvironment.appGroupID)
                Text(error).font(.footnote).textSelection(.enabled)
            }
        }
        .navigationTitle("Installation Help")
        .navigationBarTitleDisplayMode(.inline)
    }
}
