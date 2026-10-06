import SwiftUI
import GIFDeckCore

struct LibraryBrowser: View {
    @ObservedObject var model: LibraryModel
    let store: LibraryStore
    @State private var search = ""
    var body: some View {
        ScrollView {
            GIFGrid(records: model.index.records.filter { search.isEmpty || $0.metadata.originalFilename.localizedCaseInsensitiveContains(search) }, store: store)
                .padding(Theme.contentInset)
        }
        .navigationTitle("GIFs")
        .searchable(text: $search, prompt: "Search filenames")
    }
}
