#if DEBUG
import Foundation
import UniformTypeIdentifiers

/// The host owns the URL only for its completion callback. An explicitly
/// requested local video can be staged by the app or extension, never by web URL.
@MainActor
final class SocialMovieInput {
    private var continuation: CheckedContinuation<URL, Error>?
    private var timeout: Task<Void, Never>?
    private var progress: Progress?

    static func read(_ provider: NSItemProvider) async throws -> URL {
        let loader = SocialMovieInput()
        return try await loader.copy(provider)
    }

    private func copy(_ provider: NSItemProvider) async throws -> URL {
        try Task.checkCancellation()
        let type = provider.registeredTypeIdentifiers.first {
            UTType($0)?.conforms(to: .movie) == true
        } ?? UTType.movie.identifier
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { value in
                continuation = value
                timeout = Task {
                    do { try await Task.sleep(for: .seconds(12)) } catch { return }
                    finish(nil)
                }
                progress = provider.loadFileRepresentation(forTypeIdentifier: type) { [weak self] url, _ in
                    let staged = try? Self.stage(url)
                    Task { @MainActor in
                        if let self { self.finish(staged) }
                        else if let staged { try? FileManager.default.removeItem(at: staged) }
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(nil) }
        }
    }

    private nonisolated static func stage(_ url: URL?) throws -> URL {
        guard let url, url.isFileURL else { throw RecipeImportError.unavailable }
        try SocialFiles.validateFile(url, limit: SocialFiles.movieLimit)
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        guard let header = try input.read(upToCount: 12), header.count == 12,
              String(decoding: header[4..<8], as: UTF8.self) == "ftyp" else { throw RecipeImportError.unreadable }
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        do {
            try FileManager.default.copyItem(at: url, to: target)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: target.path)
            try SocialFiles.validateFile(target, limit: SocialFiles.movieLimit)
            return target
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    private func finish(_ staged: URL?) {
        timeout?.cancel()
        timeout = nil
        guard let pending = continuation else {
            if let staged { try? FileManager.default.removeItem(at: staged) }
            return
        }
        continuation = nil
        if let staged { pending.resume(returning: staged) }
        else {
            progress?.cancel()
            pending.resume(throwing: RecipeImportError.unreadable)
        }
        progress = nil
    }
}
#endif
