import SwiftUI

struct AlbumPickerView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: String?
    @State private var saving = false
    var body: some View {
        NavigationStack {
            Group {
                if model.loadingAlbums { ProgressView("Finding your albums…") }
                else if model.albumChoices.isEmpty {
                    ContentUnavailableView("No albums yet", systemImage: "photo.stack",
                        description: Text(model.errorMessage ?? "Create an album in Photos, add your GIFs, then choose it here."))
                } else {
                    List(model.albumChoices) { choice in
                        Button { selectedID = choice.id } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(choice.selection.name).foregroundStyle(.primary)
                                    Text("\(choice.gifCount) compatible GIFs").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if choice.id == selectedID { Image(systemName: "checkmark").accessibilityLabel("Selected") }
                            }
                        }.accessibilityAddTraits(choice.id == selectedID ? .isSelected : [])
                    }
                }
            }
            .navigationTitle("Choose GIF Album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use This Album") {
                        guard let choice = model.albumChoices.first(where: { $0.id == selectedID }) else { return }
                        saving = true
                        Task { await model.useAlbum(choice); saving = false }
                    }.disabled(selectedID == nil || saving || model.store == nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let error = model.storageErrorMessage ?? model.errorMessage {
                    Text(error).font(.footnote).padding().frame(maxWidth: .infinity).background(.bar)
                }
            }
        }
    }
}
