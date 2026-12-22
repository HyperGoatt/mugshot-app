#if DEBUG
import Foundation
import UniformTypeIdentifiers
import UIKit

/// An identifier for a post, never permission to resolve the link. Keep short
/// URLs distinct until a permitted source has verified the destination.
struct SocialPostLink: Hashable, Sendable {
    enum Platform: String, Codable, CaseIterable, Sendable {
        case tiktok = "TikTok"
        case instagram = "Instagram"
    }

    let platform: Platform
    let url: URL
    let isShort: Bool

    init?(_ raw: String) {
        guard raw.utf8.count <= 4096, let parts = URLComponents(string: raw),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.port == nil, let host = parts.host?.lowercased(),
              parts.percentEncodedHost?.lowercased() == host else { return nil }
        var path = parts.percentEncodedPath
        if path.last == "/" { path.removeLast() }
        func matches(_ expression: String) -> Bool {
            path.range(of: expression, options: .regularExpression) != nil
        }
        let canonicalHost: String
        switch host {
        case "www.instagram.com", "instagram.com", "m.instagram.com":
            platform = .instagram
            isShort = matches(#"^/share/(?:reel/|p/)?[-_A-Za-z0-9]{1,128}$"#)
            guard isShort || matches(#"^/(?:reel|reels|tv|p)/[-_A-Za-z0-9]{1,128}$"#) else { return nil }
            canonicalHost = "www.instagram.com"
        case "vm.tiktok.com", "vt.tiktok.com":
            guard matches(#"^/[-_A-Za-z0-9]{1,128}$"#) else { return nil }
            platform = .tiktok
            isShort = true
            canonicalHost = host
        case "www.tiktok.com", "m.tiktok.com", "tiktok.com":
            platform = .tiktok
            isShort = matches(#"^/t/[A-Za-z0-9_-]{1,128}$"#)
            guard isShort || matches(#"^/@[A-Za-z0-9._-]{1,64}/(?:video|photo)/[0-9]{1,32}$"#) else { return nil }
            canonicalHost = "www.tiktok.com"
        default: return nil
        }
        guard let clean = URL(string: "https://" + canonicalHost + path) else { return nil }
        url = clean
    }
}

/// Only this fixed vocabulary can be encoded for the optional device check.
/// An offered media representation may be a preview. It is not evidence of
/// access to the underlying movie, audio track, caption or full carousel.
struct SocialShareObservation: Codable, Equatable, Sendable {
    enum Size: String, Codable {
        case none, short, medium, long
        init(_ length: Int) {
            switch length {
            case 0: self = .none
            case 1...120: self = .short
            case 121...1000: self = .medium
            default: self = .long
            }
        }
    }
    var platform: SocialPostLink.Platform?
    var shortLink = false
    var url = false
    var plainText = false
    var attributed = false
    var title = false
    var imageCount = 0
    var movieCount = 0
    var audioCount = 0
    var textSize = Size.none
    var multipleLinks = false
    var incomplete = false
    var urlOffered = false
    var textOffered = false
}

/// In-memory evidence. Deliberately not Codable. Reading the share does not
/// follow links, request images or movies, or persist any part of the post.
@MainActor
struct SocialShareInput {
    private(set) var link: SocialPostLink?
    private(set) var observation = SocialShareObservation()
    private(set) var firstURL: URL?
    private(set) var texts: [String] = []
    private(set) var title = ""
    private(set) var suggestedName: String?
    private(set) var images: [NSItemProvider] = []
    private(set) var movies: [NSItemProvider] = []
    private(set) var caption = ""

    static func read(_ items: [NSExtensionItem], timeout: TimeInterval = 2.5) async -> Self {
        var result = Self()
        let deadline = ProcessInfo.processInfo.systemUptime + min(5, max(0.01, timeout))
        var attachmentCount = 0
        if items.count > 12 { result.observation.incomplete = true }
        for item in items.prefix(12) {
            if let value = item.attributedContentText?.string, !value.isEmpty {
                result.observation.attributed = true
                result.append(value)
            }
            if let value = item.attributedTitle?.string, !value.isEmpty {
                result.observation.title = true
                if result.title.isEmpty { result.title = String(value.prefix(200)) }
            }
            for provider in item.attachments ?? [] {
                guard attachmentCount < 24, !Task.isCancelled else {
                    result.observation.incomplete = true
                    break
                }
                attachmentCount += 1
                if result.suggestedName == nil { result.suggestedName = provider.suggestedName.map { String($0.prefix(256)) } }
                func offers(_ type: UTType) -> Bool { provider.hasItemConformingToTypeIdentifier(type.identifier) }
                if offers(.image) { result.images.append(provider) }
                if offers(.movie) || offers(.video) { result.movies.append(provider) }
                if offers(.audio) { result.observation.audioCount += 1 }
                if offers(.url), !offers(.fileURL) {
                    result.observation.urlOffered = true
                    if let value = await ShareItemRead().load(provider, type: .url, deadline: deadline),
                       value.utf8.count <= 4096, let url = URL(string: value),
                       !url.isFileURL, url.scheme != nil {
                        result.observation.url = true
                        if result.firstURL == nil { result.firstURL = url }
                        result.identify(value)
                    } else { result.observation.incomplete = true }
                }
                if offers(.plainText) {
                    result.observation.textOffered = true
                    if let value = await ShareItemRead().load(provider, type: .plainText, deadline: deadline) {
                        result.observation.plainText = true
                        result.append(value)
                    } else { result.observation.incomplete = true }
                }
            }
        }
        result.observation.imageCount = result.images.count
        result.observation.movieCount = result.movies.count
        result.finish()
        return result
    }

    private mutating func append(_ text: String) {
        guard !text.isEmpty else { return }
        let remaining = RecipeReader.limit - texts.reduce(0) { $0 + $1.utf8.count + 1 }
        guard texts.count < 8, remaining > 0 else { observation.incomplete = true; return }
        let chunk = String(decoding: text.utf8.prefix(remaining), as: UTF8.self).recipeTrim
        if text.utf8.count > remaining { observation.incomplete = true }
        if !chunk.isEmpty, !texts.contains(chunk) { texts.append(chunk) }
    }

    private mutating func identify(_ string: String) {
        guard let candidate = SocialPostLink(string), !observation.multipleLinks else { return }
        if link == nil || link == candidate { link = candidate }
        else { observation.multipleLinks = true; link = nil }
    }

    private mutating func finish() {
        let pattern = #"(?i)https?://[^\s<>]+"#
        var clean: [String] = []
        for value in texts {
            var remainder = value
            while let range = remainder.range(of: pattern, options: .regularExpression) {
                let token = String(remainder[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,!);]"))
                identify(token)
                remainder.removeSubrange(range)
            }
            let body = remainder.recipeTrim
            if !body.isEmpty, !clean.contains(body) { clean.append(body) }
        }
        caption = clean.joined(separator: "\n")
        observation.platform = link?.platform
        observation.shortLink = link?.isShort == true
        observation.textSize = .init(caption.count)
    }
}

/// A misbehaving host must not hold the extension open. Late callbacks are
/// safely ignored, including a callback racing the deadline.
@MainActor
private final class ShareItemRead {
    private var pending: CheckedContinuation<String?, Never>?
    private var timer: Task<Void, Never>?

    func load(_ provider: NSItemProvider, type: UTType, deadline: TimeInterval) async -> String? {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0, !Task.isCancelled else { return nil }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                pending = continuation
                timer = Task {
                    do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
                    finish(nil)
                }
                if type == .url, provider.canLoadObject(ofClass: NSURL.self) {
                    provider.loadObject(ofClass: NSURL.self) { [weak self] object, _ in
                        let value = (object as? URL)?.absoluteString
                        Task { @MainActor in self?.finish(value) }
                    }
                    return
                }
                provider.loadItem(forTypeIdentifier: type.identifier) { [weak self] object, _ in
                    let text: String?
                    switch object {
                    case let url as URL: text = url.absoluteString
                    case let value as String: text = value
                    case let value as NSAttributedString: text = value.string
                    case let data as Data where data.count <= 131_072:
                        text = String(data: data, encoding: .utf8)
                    default: text = nil
                    }
                    Task { @MainActor in self?.finish(text) }
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(nil) }
        }
    }

    private func finish(_ value: String?) {
        timer?.cancel()
        timer = nil
        let continuation = pending
        pending = nil
        continuation?.resume(returning: value)
    }
}
#endif
