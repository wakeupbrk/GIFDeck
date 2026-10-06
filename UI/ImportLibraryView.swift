import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import GIFDeckCore

struct ImportLibraryView: View {
    @ObservedObject var model: ImportLibraryModel
    let insert: (GIFRecord) -> Void
    let expand: () -> Void
    var isExpanded = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var removing: GIFRecord?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var typeSize

    private var buildLabel: String {
        "Build \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?")"
    }
    private var busy: Bool { model.isImporting || model.isInserting }

    var body: some View {
        VStack(spacing: 0) {
            LibraryChrome { header }
            .padding(.horizontal, Theme.contentInset)
            .padding(.top, Theme.controlGap)
            .padding(.bottom, Theme.contentInset)

            libraryContent.frame(maxWidth: .infinity, maxHeight: .infinity)
            feedback
        }
        .background(reduceTransparency ? Color(uiColor: .systemBackground) : .clear)
        .tint(Theme.accent)
        .photosPicker(isPresented: $showPhotos, selection: $photos, maxSelectionCount: 0,
            matching: .images, preferredItemEncoding: .current)
        .onChange(of: photos) { _, values in
            guard !values.isEmpty else { return }
            photos = []; model.importPhotos(values)
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): model.importFiles(urls)
            case .failure(let error): model.errorMessage = error.localizedDescription
            }
        }
        .confirmationDialog("Remove this image from GIFDeck?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            if let record = removing { Button("Remove Image", role: .destructive) { model.remove(record); removing = nil } }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { Text("The original in Photos or Files stays untouched.") }
    }

    private var header: some View {
        HStack(spacing: Theme.controlGap) {
            VStack(alignment: .leading, spacing: 2) {
                Text("GIFDeck").font(Theme.titleFont)
                HStack(spacing: Theme.controlGap) {
                    Text("\(model.index.records.count) saved")
                    Text(buildLabel)
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("GIFDeck, \(model.index.records.count) saved images, \(buildLabel)")
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.controlGap)
            Menu {
                Button("Add Photos", systemImage: "photo.on.rectangle") { showPhotos = true }
                Button("Add Files", systemImage: "folder") { showFiles = true }
            } label: {
                Group {
                    if typeSize.isAccessibilitySize {
                        Image(systemName: "plus")
                    } else {
                        Label("Add", systemImage: "plus")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Theme.contentInset)
                .frame(minWidth: Theme.controlHeight, minHeight: Theme.controlHeight)
                .modifier(LibraryControlSurface(interactive: true))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add images")
            .disabled(busy || model.store == nil)
            Button {
                expand()
            } label: {
                Image(systemName: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: Theme.controlHeight, height: Theme.controlHeight)
                    .modifier(LibraryControlSurface(circular: true, interactive: true))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .accessibilityLabel(isExpanded ? "Collapse library" : "Expand library")
        }
    }

    @ViewBuilder private var libraryContent: some View {
        if model.store == nil {
            ContentUnavailableView("Library couldn’t open", systemImage: "externaldrive.badge.exclamationmark",
                description: Text(model.errorMessage ?? "Check available iPhone storage and reopen GIFDeck in Messages."))
        } else if model.index.records.isEmpty {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: "photo.stack").font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
                    Text("Your favorites, one tap away").font(.title3.weight(.semibold))
                    Text("Add GIFs and photos once. Find them here in every conversation.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Add Photos", systemImage: "plus") { showPhotos = true }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        .controlSize(.large).disabled(busy)
                    Button("Add from Files", systemImage: "folder") { showFiles = true }
                        .frame(minHeight: Theme.controlHeight).disabled(busy)
                }
                .padding(Theme.contentInset * 2).frame(maxWidth: .infinity)
            }
        } else if let store = model.store {
            ScrollView {
                GIFGrid(records: model.index.records, store: store, animate: model.isActive,
                    selection: insert, removal: { removing = $0 })
                    .padding(.horizontal, Theme.contentInset)
                    .padding(.bottom, Theme.contentInset)
                    .allowsHitTesting(!busy)
                }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    @ViewBuilder private var feedback: some View {
        if model.isImporting || model.isInserting || model.errorMessage != nil || model.status != nil {
            VStack(alignment: .leading, spacing: Theme.controlGap) {
                if model.isImporting {
                    HStack(spacing: Theme.controlGap) {
                        ProgressView(value: Double(model.completed), total: Double(max(1, model.total)))
                        Text("\(model.completed)/\(model.total)").font(.caption).monospacedDigit()
                        Button("Stop") { model.cancelImport() }.frame(minHeight: Theme.controlHeight)
                    }
                } else if model.isInserting {
                    HStack { ProgressView(); Text("Adding to message…").font(.footnote) }
                }
                if let error = model.errorMessage, model.store != nil {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.footnote).accessibilityAddTraits(.updatesFrequently)
                } else if let status = model.status {
                    HStack(alignment: .top, spacing: Theme.controlGap) {
                        Label(status, systemImage: "checkmark.circle").font(.footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.updatesFrequently)
                        Button { model.status = nil } label: {
                            Image(systemName: "xmark").frame(width: Theme.controlHeight, height: Theme.controlHeight)
                        }.buttonStyle(.plain).accessibilityLabel("Dismiss status")
                    }
                }
            }
            .padding(.horizontal, Theme.contentInset)
            .padding(.vertical, Theme.controlGap)
            .modifier(LibraryControlSurface())
            .padding(.horizontal, Theme.contentInset)
            .padding(.bottom, Theme.controlGap)
        }
    }
}
