import SwiftUI
import Photos

struct HomeView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.openURL) private var openURL
    var body: some View {
        NavigationStack {
            List {
                if let error = model.storageErrorMessage {
                    Section {
                        Label("Installation needs App Group access", systemImage: "exclamationmark.triangle")
                            .font(.headline)
                        Text("GIFDeck can’t share its local library with Messages in this installation. Photos access alone won’t fix this.")
                        NavigationLink("How to fix this installation") { SharedLibraryIssueView(error: error) }
                    } footer: {
                        Text("Album setup becomes available after both targets are signed with the same App Group.")
                    }
                } else if model.index.album == nil {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Your GIFs, ready in Messages", systemImage: "rectangle.stack")
                                .font(.headline)
                            Text(model.permissionExplanation).foregroundStyle(.secondary)
                            Button("Choose GIF Album", systemImage: "photo.on.rectangle") {
                                Task { await model.chooseAlbum() }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.store == nil || model.loadingAlbums)
                        }
                        .padding(.vertical, 8)
                    } footer: { Text("Choose an album containing your GIFs. GIFDeck never modifies your Photos library.") }
                } else {
                    Section("Album") {
                        Button { Task { await model.chooseAlbum() } } label: {
                            HStack {
                                Label(model.index.album?.name ?? "GIFs", systemImage: "photo.stack")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            }
                        }.disabled(model.isSyncing)
                    }
                    Section {
                        LabeledContent("GIFs on this iPhone", value: model.index.cachedCount.formatted())
                        if model.index.unavailableCount > 0 {
                            LabeledContent("Unavailable locally", value: model.index.unavailableCount.formatted())
                        }
                        LabeledContent("Last Synced") {
                            if let date = model.index.lastCompletedSync { Text(date, style: .relative) }
                            else { Text("Not yet") }
                        }
                        if let progress = model.progress, progress.total > 0 {
                            VStack(alignment: .leading) {
                                ProgressView(value: Double(progress.completed), total: Double(progress.total))
                                Text("Caching \(progress.completed) of \(progress.total) GIFs").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Button { model.sync() } label: {
                            HStack {
                                Label(model.isSyncing ? "Syncing…" : "Sync Now", systemImage: "arrow.clockwise")
                                Spacer()
                                if model.isSyncing { ProgressView() }
                            }
                        }.disabled(model.isSyncing || model.store == nil)
                        if let store = model.store, !model.index.records.isEmpty {
                            NavigationLink("Browse GIFs") { LibraryBrowser(model: model, store: store) }
                        }
                    } header: { Text("Library") } footer: {
                        if model.index.records.isEmpty && !model.isSyncing {
                            Text("No GIFs yet. Add GIFs to ‘\(model.index.album?.name ?? "your album")’ in Photos and they’ll appear here.")
                        }
                    }
                }
                if let notice = model.index.notice { Section { Label(notice, systemImage: "info.circle") } }
                if let error = model.errorMessage, model.storageErrorMessage == nil {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.primary)
                        if model.authorization == .limited || model.authorization == .denied {
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }
                        }
                    }
                }
                Section {
                    Label("Local Only", systemImage: "checkmark.shield")
                    Text("GIFDeck stores your GIF library only on this iPhone. No cloud. No account. No tracking.")
                        .font(.footnote).foregroundStyle(.secondary)
                } footer: { Text("In Messages, press +, open GIFDeck, tap a GIF, then press Send.") }
            }
            .navigationTitle("GIFDeck")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { SettingsView(model: model) } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $model.showAlbumPicker) { AlbumPickerView(model: model) }
        }
    }
}
