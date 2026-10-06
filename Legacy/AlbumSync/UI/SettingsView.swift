import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: LibraryModel
    @State private var confirmClear = false
    var body: some View {
        Form {
            if let error = model.storageErrorMessage {
                Section {
                    Label("Shared library unavailable", systemImage: "exclamationmark.triangle")
                    NavigationLink("Installation Help") { SharedLibraryIssueView(error: error) }
                } footer: { Text("Both GIFDeck targets need matching App Group signing. Photos permission is separate.") }
            }
            Section {
                if model.store != nil {
                    Button("Change Album") { Task { await model.chooseAlbum() } }.disabled(model.isSyncing)
                }
                Button("Rebuild Library") { Task { await model.clearCache(rebuild: true) } }.disabled(model.isSyncing || model.index.album == nil)
                Button("Clear Local Cache", role: .destructive) { confirmClear = true }.disabled(model.isSyncing || model.store == nil)
            } header: { Text("Library") } footer: { Text("Clearing or rebuilding only changes GIFDeck’s copies. Your GIFs in Photos remain untouched.") }
            Section {
                NavigationLink("Privacy") { PrivacyView() }
                NavigationLink("About") {
                    Form {
                        Section { LabeledContent("GIFDeck", value: "1.0.0"); Text("My GIFs. My phone. Nothing leaves the device until I choose to send a GIF in Messages.") }
                        Section("How to use") { Text("Choose a Photos album, let the local sync finish, then open Messages → + → GIFDeck. Tap a GIF to insert it, then press Send.") }
                        Section("Refresh") { Text("GIFDeck refreshes while open and whenever it becomes active. Messages uses the shared cache and tries a local refresh when full Photos authorization is available. iOS does not guarantee updates while the app is terminated.") }
                    }.navigationTitle("About")
                }
            }
            if let error = model.errorMessage, model.storageErrorMessage == nil { Section { Text(error) } }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Clear GIFDeck’s local copies?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear Local Cache", role: .destructive) { Task { await model.clearCache(rebuild: false) } }
        } message: { Text("Your Photos album is preserved. Press Sync Now to restore the GIFDeck library.") }
    }
}

struct PrivacyView: View {
    var body: some View {
        Form {
            Section("Only on this iPhone") {
                Text("Original GIFs, the library index, album selection, and previews stay on your iPhone. The shared library is excluded from device backups.")
                Text("No accounts, servers, downloads, analytics, advertising, or tracking. GIFDeck never enables network access in PhotoKit.")
            }
            Section("Photos access") { Text("Full Photos Access lets GIFDeck list your albums and follow the album you choose. GIFDeck reads that album and never edits or deletes anything in Photos. Assets whose originals are not on this iPhone appear as unavailable.") }
            Section("Messages") { Text("Tapping a GIF inserts the original local file into the Messages composer. Only when you press Send does Apple Messages send it to your recipient. GIFDeck has no upload service.") }
        }.navigationTitle("Privacy")
    }
}
