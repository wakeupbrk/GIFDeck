import SwiftUI
import GIFDeckCore

struct GIFGrid: View {
    let records: [GIFRecord]
    let store: LibraryStore
    var animate = true
    var selection: ((GIFRecord) -> Void)?
    var removal: ((GIFRecord) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Theme.minimumGIFWidth), spacing: Theme.gridGap)], spacing: Theme.gridGap) {
            ForEach(records) { record in
                Button {
                    selection?(record)
                } label: {
                    GeometryReader { geometry in
                        ZStack {
                            Theme.previewSurface
                            if let name = record.cachedFilename, let url = try? store.fileURL(name), record.availability == .cached {
                                VisibleGIFPreview(url: url, animate: animate && !reduceMotion)
                                    .frame(width: geometry.size.width, height: geometry.size.height)
                            } else {
                                Image(systemName: "photo.badge.exclamationmark")
                                    .font(.title2).foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) {
                        if GIFDetection.isGIF(uti: record.metadata.resourceUTI, filename: record.metadata.originalFilename), !typeSize.isAccessibilitySize {
                            Text("GIF").font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.mediaBadgeText)
                                .padding(.horizontal, 5).padding(.vertical, 3)
                                .background(Theme.mediaBadgeSurface, in: RoundedRectangle(cornerRadius: 5))
                                .padding(6).accessibilityHidden(true)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.previewRadius, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: Theme.previewRadius))
                }
                .buttonStyle(LibraryTileStyle())
                .contextMenu {
                    if let removal { Button("Remove Image", systemImage: "trash", role: .destructive) { removal(record) } }
                }
                .disabled(record.availability != .cached || selection == nil)
                .accessibilityLabel(record.metadata.originalFilename)
                .accessibilityValue(record.availability == .cached ? (GIFDetection.isGIF(uti: record.metadata.resourceUTI, filename: record.metadata.originalFilename) ? "GIF" : "Image") : "Original unavailable locally")
                .accessibilityHint(selection == nil ? "" : "Inserts this image into the Messages composer. Press Send in Messages to send it.")
                .accessibilityAction(named: "Remove Image") { removal?(record) }
            }
        }
    }
}

private struct VisibleGIFPreview: View {
    let url: URL
    let animate: Bool
    @State private var isVisible = false
    var body: some View {
        AnimatedGIFView(url: url, animate: animate && isVisible)
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
    }
}
