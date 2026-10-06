import Messages
import SwiftUI
import GIFDeckCore

@MainActor final class MessagesViewController: MSMessagesAppViewController {
    private let model = ImportLibraryModel()
    private var host: UIHostingController<ImportLibraryView>?
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isOpaque = false
        let root = ImportLibraryView(model: model,
            insert: { [weak self] record in self?.insert(record) },
            expand: { [weak self] in
                guard let self else { return }
                requestPresentationStyle(presentationStyle == .expanded ? .compact : .expanded)
            }, isExpanded: presentationStyle == .expanded)
        let host = UIHostingController(rootView: root)
        host.view.backgroundColor = .clear
        host.view.isOpaque = false
        self.host = host
        addChild(host); view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }
    override func didTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.didTransition(to: presentationStyle)
        host?.rootView.isExpanded = presentationStyle == .expanded
    }
    override func didBecomeActive(with conversation: MSConversation) {
        super.didBecomeActive(with: conversation); model.activate()
    }
    override func willResignActive(with conversation: MSConversation) {
        model.deactivate(); super.willResignActive(with: conversation)
    }
    private func insert(_ record: GIFRecord) {
        guard !model.isInserting, !model.isImporting, let conversation = activeConversation, let store = model.store else { return }
        model.isInserting = true; model.errorMessage = nil; model.status = nil
        Task { [weak self] in
            guard let self else { return }
            defer { model.isInserting = false }
            do {
                let lease = try await store.acquireLease()
                defer { withExtendedLifetime(lease) {} }
                let index = try await store.read().index
                guard let current = index.records.first(where: { $0.id == record.id }),
                      current.availability == .cached, let name = current.cachedFilename else { throw ImportError.missingImage }
                let url = try store.fileURL(name)
                guard FileManager.default.fileExists(atPath: url.path) else { throw ImportError.missingImage }
                let original = URL(fileURLWithPath: current.metadata.originalFilename).lastPathComponent
                let ext = url.pathExtension
                let alternate = original.lowercased().hasSuffix(".\(ext.lowercased())") ? original : "GIFDeck.\(ext)"
                try await conversation.insertAttachment(url, withAlternateFilename: alternate)
                model.status = "Image inserted. Press Send in Messages."
                LocalLog.messages.info("A local image attachment was inserted into the composer.")
                if presentationStyle == .expanded {
                    requestPresentationStyle(.compact)
                }
            } catch { model.errorMessage = error.localizedDescription }
        }
    }
}
