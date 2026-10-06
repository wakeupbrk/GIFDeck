import SwiftUI
import UIKit
import GIFDeckCore

@MainActor private enum PreviewCache {
    static let posters = NSCache<NSURL, UIImage>()
    static func cache(_ image: UIImage, url: URL) {
        posters.totalCostLimit = 12 * 1024 * 1024
        posters.setObject(image, forKey: url as NSURL, cost: Int(image.size.width * image.size.height * 4))
    }
}

@MainActor final class GIFImageView: UIImageView {
    private var playback: Task<Void, Never>?
    private var currentURL: URL?
    var allowAnimation = true
    func configure(url: URL, animate: Bool) {
        guard currentURL != url || allowAnimation != animate else { return }
        stop(); currentURL = url; allowAnimation = animate
        image = PreviewCache.posters.object(forKey: url as NSURL)
        if window != nil { start() }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() } else { start() }
    }
    private func start() {
        guard playback == nil, let currentURL else { return }
        let animate = allowAnimation && !UIAccessibility.isReduceMotionEnabled
        let decoder = GIFPreviewDecoder(url: currentURL, maxPixels: 180)
        playback = Task { [weak self] in
            var frameIndex = 0
            while !Task.isCancelled {
                guard self != nil else { break }
                // Lazy grids may create cells outside the viewport. Pause their decoding,
                // without using a global quota that can freeze lower visible rows.
                if animate && self?.isVisibleInViewport != true {
                    do { try await Task.sleep(for: .milliseconds(120)) } catch { break }
                    continue
                }
                guard let frame = await decoder.frame(at: frameIndex), !Task.isCancelled else { break }
                let image = UIImage(cgImage: frame.image)
                self?.image = image
                if frameIndex == 0 { PreviewCache.cache(image, url: currentURL) }
                guard animate && frame.isAnimated else { break }
                frameIndex = frame.nextIndex
                do { try await Task.sleep(for: .seconds(frame.delay)) } catch { break }
            }
        }
    }
    private var isVisibleInViewport: Bool {
        guard let window, !isHidden, alpha > 0.01, !bounds.isEmpty else { return false }
        var visibleRect = convert(bounds, to: window).intersection(window.bounds)
        var ancestor = superview
        while let view = ancestor {
            guard !view.isHidden, view.alpha > 0.01 else { return false }
            if view.clipsToBounds {
                visibleRect = visibleRect.intersection(view.convert(view.bounds, to: window))
            }
            if visibleRect.isEmpty || visibleRect.isNull { return false }
            ancestor = view.superview
        }
        return !visibleRect.isEmpty && !visibleRect.isNull
    }

    func stop() {
        playback?.cancel(); playback = nil
    }
}

struct AnimatedGIFView: UIViewRepresentable {
    let url: URL
    var animate = true
    func makeUIView(context: Context) -> GIFImageView {
        let view = GIFImageView()
        view.contentMode = .scaleAspectFill; view.clipsToBounds = true
        view.isAccessibilityElement = false
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }
    func updateUIView(_ uiView: GIFImageView, context: Context) { uiView.configure(url: url, animate: animate) }
    static func dismantleUIView(_ uiView: GIFImageView, coordinator: ()) { uiView.stop() }
}
