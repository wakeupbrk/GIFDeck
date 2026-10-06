import SwiftUI
import GIFDeckCore

struct MessagesView: View {
    @ObservedObject var model: MessagesLibraryModel
    let insert: (GIFRecord) -> Void
    let openApp: () -> Void
    let expand: () -> Void
    @State private var query = ""
    private var records: [GIFRecord] {
        model.index.records.filter { query.isEmpty || $0.metadata.originalFilename.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        VStack(spacing: 0) {
            if model.index.album != nil {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Search filenames", text: $query).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityLabel("Search GIF filenames")
                    if model.isRefreshing { ProgressView().controlSize(.small).accessibilityLabel("Refreshing library") }
                    Button(action: expand) { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                        .frame(minWidth: 44, minHeight: 44).accessibilityLabel("Expand GIF picker")
                    Button(action: openApp) { Image(systemName: "gearshape") }
                        .frame(minWidth: 44, minHeight: 44).accessibilityLabel("Open GIFDeck")
                }.padding(.horizontal, Theme.contentInset)
                Divider()
            }
            if model.store == nil {
                ScrollView {
                    VStack(spacing: 12) {
                        Label("Installation needs App Group access", systemImage: "exclamationmark.triangle").font(.headline)
                        Text("GIFDeck and its Messages extension can’t share a local library in this installation.")
                        Text(AppEnvironment.profileGroupExplanation).font(.footnote).foregroundStyle(.secondary)
                        Button("Open GIFDeck for installation help", action: openApp).buttonStyle(.borderedProminent)
                        if let error = model.errorMessage { Text(error).font(.footnote).foregroundStyle(.secondary) }
                    }.padding()
                }
            } else if model.index.album == nil {
                VStack(spacing: 12) {
                    Text("No GIF album selected.").font(.headline)
                    if let notice = model.index.notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
                    Button("Open GIFDeck", action: openApp).buttonStyle(.borderedProminent)
                }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.index.records.isEmpty {
                VStack(spacing: 12) {
                    Text(model.isRefreshing ? "Building your local library…" : "No GIFs yet").font(.headline)
                    Text("Add GIFs to ‘\(model.index.album?.name ?? "your album")’ in Photos.").font(.footnote).foregroundStyle(.secondary)
                    Button("Open GIFDeck", action: openApp).buttonStyle(.bordered)
                }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if records.isEmpty {
                ContentUnavailableView.search(text: query)
            } else if let store = model.store {
                ScrollView {
                    GIFGrid(records: records, store: store, animate: model.isActive, selection: insert)
                        .padding(Theme.contentInset).allowsHitTesting(!model.isInserting)
                }.scrollDismissesKeyboard(.interactively)
            }
            if let error = model.errorMessage, model.store != nil {
                Text(error).font(.footnote).foregroundStyle(.primary).padding(8)
                    .accessibilityAddTraits(.updatesFrequently)
            } else if let hint = model.refreshHint {
                Button(hint, action: openApp).font(.footnote).padding(8)
            } else if let status = model.status {
                Text(status).font(.footnote).foregroundStyle(.secondary).padding(8)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .background(Color(uiColor: .systemBackground))
    }
}
