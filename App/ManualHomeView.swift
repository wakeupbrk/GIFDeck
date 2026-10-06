import SwiftUI

struct ManualHomeView: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("Your library lives in Messages", systemImage: "photo.stack").font(.headline)
                    Text("Add GIFs and pictures directly inside GIFDeck in Messages. They stay saved for any conversation—no album selection or syncing.")
                    Button("Open Messages", systemImage: "message") {
                        if let url = URL(string: "sms:") { openURL(url) }
                    }.buttonStyle(.borderedProminent)
                }
                Section("Add your images once") {
                    Label("Open a conversation in Messages", systemImage: "1.circle")
                    Label("Tap +, then GIFDeck Fresh", systemImage: "2.circle")
                    Label("Tap Add → Add Photos or Add Files", systemImage: "3.circle")
                    Text("Select images, then return to your saved library. Tap an image to insert it and press Send.").foregroundStyle(.secondary)
                }
                Section("Saved on this iPhone") {
                    Text("Imported originals are copied into GIFDeck’s Messages library. Changing or deleting the originals does not remove your saved copies.")
                    Text("There is no account, server, or automatic Photos access. Reinstalling or deleting GIFDeck can erase its library; keep your originals.").font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    LabeledContent("Version", value: "1.1 • Build 8")
                }
            }.navigationTitle("GIFDeck Fresh")
        }
    }
}
