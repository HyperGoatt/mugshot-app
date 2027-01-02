#if DEBUG
import Foundation
@preconcurrency import LinkPresentation
import UniformTypeIdentifiers

/// One explicit Saved request. Link Presentation may provide a representative
/// image or clip. A remote player URL is never a media file or a fetch target.
@MainActor
enum SocialPreviewReader {
    static func read(_ link: SocialPostLink) async throws -> SocialFindings {
        let provider = LPMetadataProvider()
        provider.shouldFetchSubresources = true
        // A valid Reel preview took over 17 seconds on cold launch. This
        // budget applies to a requested check in the app, never the sheet.
        let limit: TimeInterval = link.platform == .instagram ? 20 : 10
        provider.timeout = limit
        var request = URLRequest(url: link.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: limit)
        request.httpShouldHandleCookies = false
        let metadata = try await withTaskCancellationHandler {
            try await provider.startFetchingMetadata(for: request)
        } onCancel: {
            Task { @MainActor in provider.cancel() }
        }
        try Task.checkCancellation()
        guard let original = metadata.originalURL, let resolved = metadata.url,
              link.acceptsPreview(original: original.absoluteString, resolved: resolved.absoluteString) else {
            throw RecipeImportError.unsupported
        }
        var evidence = [SocialEvidence]()
        if let movie = metadata.videoProvider, movie.hasItemConformingToTypeIdentifier(UTType.movie.identifier),
           let file = try? await SocialMovieInput.read(movie) {
            defer { try? FileManager.default.removeItem(at: file) }
            if let reading = try? await SocialMovieReader.read(file) {
                evidence += reading.evidence
            }
        }
        try Task.checkCancellation()
        if let image = metadata.imageProvider,
           let bytes = await SocialShareInput.image(image, until: ProcessInfo.processInfo.systemUptime + 4),
           let text = try? await RecipeSourceLoader.text(in: bytes) {
            if let capture = SocialPosterSamples.active, let bitmap = try? RecipeSourceLoader.thumbnail(bytes, size: 768) {
                capture.offer(bitmap, at: .preview)
            }
            evidence.append(.init(kind: .slide, position: 1, text: text))
        }
        try Task.checkCancellation()
        // A social title is often only a creator's display name. Keep only
        // explicitly labelled facts with a location or preparation context.
        let caption = SocialReader.labelledTitle(metadata.title)
        var findings = SocialReader.read(source: link.url.absoluteString, caption: caption, supplemental: evidence)
        findings.credit = SocialPreviewCredit(request: link, original: original.absoluteString,
                                              resolved: resolved.absoluteString)
        return findings
    }
}
#endif
