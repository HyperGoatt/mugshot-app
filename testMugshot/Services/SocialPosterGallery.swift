#if DEBUG
import Combine
import Foundation
@preconcurrency import LinkPresentation
import UIKit
@preconcurrency import Vision

/// A report can describe several drinks, stops and batches. A preview of
/// the whole post can only be used when a single subject was established.
struct SocialPosterOrigin: Sendable {
    let item: SocialTicket.SavedItem
    let branch: String?
    let owner: LocalAccountScope

    init(item: SocialTicket.SavedItem, branch: String?, owner: LocalAccountScope) {
        self.item = item
        self.branch = branch
        self.owner = owner
    }

    init?(ticket: SocialTicket, owner: LocalAccountScope) {
        guard ticket.owner == owner.defaultsComponent, ticket.isFinished, ticket.action != .linkOnly,
              !ticket.unavailable, !ticket.awaitingAssist, ticket.excluded.isEmpty, ticket.completed.count == 1,
              ticket.findings.isEmpty, ticket.savedItems.count == 1, let item = ticket.savedItems.first,
              ticket.completed.values.first == item.id, !ticket.findings.incomplete,
              ticket.action == .selection || ticket.action == .whenReady,
              item.kind != .component || item.parts.isEmpty,
              let link = SocialPostLink(ticket.source), !link.isShort || ticket.findings.credit?.valid(for: ticket.source) == true,
              !ticket.source.isEmpty else { return nil }
        if item.kind == .cafe {
            guard ticket.cafeSources.count == 1, ticket.cafeSources.first?.placeID.isEmpty == false else { return nil }
        } else if !ticket.cafeSources.isEmpty { return nil }
        self.init(item: item, branch: ticket.cafeSources.first?.placeID, owner: owner)
    }

    var target: PrivateCoverTarget { item.kind == .cafe ? .cafe(item.id) : .recipe(item.id) }

    func matches(_ key: PrivateCoverTarget, branch candidate: String?, owner active: LocalAccountScope) -> Bool {
        guard key == target, owner == active else { return false }
        switch key {
        case .recipe: return branch == nil && (item.kind == .drink || (item.kind == .component && item.parts.isEmpty))
        case .cafe: return item.kind == .cafe && branch != nil && branch == candidate
        }
    }
}

struct SocialPosterScore {
    var subject: Float
    var aesthetic: Float
    var text: Float
    var face: Bool
    var utility: Bool
    var rank: Float? {
        guard !face, subject >= 0.16, aesthetic >= 0.12, text < 0.17 else { return nil }
        // Vision also flags some text-free photos of tools, coffee makers
        // and syrup bottles as utilitarian. Require stronger evidence there.
        if utility && (text > 0 || subject < 0.45 || aesthetic < 0.72) { return nil }
        return 0.55 * aesthetic + 0.45 * subject - 1.5 * text - (utility ? 0.15 : 0)
    }

    /// Semantic score alone cannot associate an image with a recipe. The
    /// source and branch checks happen before and after local image scoring.
    static func subjectScore(_ scores: [String: Float], for item: SocialTicket.SavedItem,
                             text: CGFloat) -> Float {
        func peak(_ names: String...) -> Float { names.compactMap { scores[$0] }.max() ?? 0 }
        guard peak("illustrations", "drawing", "cartoon", "screen", "screenshot", "logo") < 0.07,
              peak("package", "packaging", "box", "carton") < 0.2 else { return 0 }
        switch item.kind {
        case .drink:
            let drinks = peak("beverage", "drink", "drinking_glass", "glass", "cup", "mug", "latte", "espresso",
                              "coffee", "tea", "cocktail", "smoothie", "juice", "milkshake")
            return peak("bottle") >= drinks ? 0 : drinks
        case .cafe:
            let place = peak("cafe", "coffee_shop", "coffeehouse", "restaurant", "storefront", "bakery", "shop",
                             "building", "store", "facade")
            let seating = min(peak("table"), peak("chair", "armchair", "bench"), peak("window", "counter"))
            return max(place, seating)
        case .component:
            guard peak("coffee", "latte", "espresso", "cocktail") < 0.16 else { return 0 }
            let name = item.name.lowercased()
            if name.contains("syrup"), text == 0, peak("condiment", "seasonings") >= 0.04 {
                return peak("bottle", "jar", "syrup")
            }
            if name.contains("foam"), text == 0, peak("pitcher", "jug") >= 0.04 {
                return peak("foam", "cream", "smoothie", "milkshake")
            }
            guard peak("drink", "beverage", "cup", "mug") < 0.16 else { return 0 }
            return peak("syrup", "jar", "foam", "whipped_cream", "cream", "bowl", "sauce")
        }
    }

    static func best(_ samples: [SocialPosterSamples.Slot: Data], item: SocialTicket.SavedItem) -> [Data] {
        var ranked: [(score: Float, bytes: Data)] = []
        for (slot, bytes) in samples {
            if Task.isCancelled { return [] }
            autoreleasepool {
                guard let image = try? RecipeSourceLoader.thumbnail(bytes, size: 768),
                      min(image.width, image.height) >= 200 else { return }
                let faces = VNDetectFaceRectanglesRequest()
                let words = VNDetectTextRectanglesRequest()
                let quality = VNCalculateImageAestheticsScoresRequest()
                let labels = VNClassifyImageRequest()
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                do { try handler.perform([faces, words, quality, labels]) } catch { return }
                guard let aesthetic = quality.results?.first, let classifications = labels.results,
                      let text = words.results, let people = faces.results else { return }
                let area = text.reduce(CGFloat.zero) { $0 + $1.boundingBox.width * $1.boundingBox.height }
                let identifiers = classifications.prefix(24).map { ($0.identifier.lowercased(), $0.confidence) }
                let subject = subjectScore(Dictionary(identifiers, uniquingKeysWith: max), for: item, text: area)
                let features = Self(subject: subject, aesthetic: aesthetic.overallScore, text: Float(area),
                                    face: !people.isEmpty, utility: aesthetic.isUtility)
                guard var rank = features.rank else { return }
                switch slot {
                case .creator: rank += 0.20
                case .preview: rank += 0.10
                case .frame(let i) where i > 0: rank += 0.06
                default: break
                }
                // Extreme panoramas and very tall stills crop poorly in both views.
                rank -= max(0, abs(log(Float(image.width) / Float(image.height))) - 0.4) * 0.18
                ranked.append((rank, bytes))
            }
        }
        return ranked.sorted { $0.score > $1.score }.prefix(3).map(\.bytes)
    }
}

/// On-screen previews only. Source images never enter the Home media
/// directory, pending visit payload, shared lists, receipts or analytics.
@MainActor
final class SocialPosterGallery: ObservableObject {
    static let shared = SocialPosterGallery()
    private typealias Target = PrivateCoverTarget
    private struct Entry {
        let receipt: UUID
        let owner: LocalAccountScope
        let expires: Date
        var choices: [UIImage]
    }
    private var entries: [Target: Entry] = [:]
    private var tasks: [Target: Task<Void, Never>] = [:]
    private var tried: [Target: UUID] = [:]
    private var pending: [UUID: SocialPosterSamples] = [:]
    private var subscriptions = Set<AnyCancellable>()
    private var generation = UUID()
    @Published private(set) var revision = 0

    private init() {
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.didReceiveMemoryWarningNotification] {
            NotificationCenter.default.publisher(for: name).sink { [weak self] _ in
                Task { @MainActor in self?.clear() }
            }.store(in: &subscriptions)
        }
    }

    func clear() {
        generation = UUID()
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        tried.removeAll()
        entries.removeAll()
        pending.removeAll()
        revision &+= 1
    }

    func discard(_ id: UUID) {
        pending[id] = nil
        for key in Array(tried.keys) where tried[key] == id {
            tasks.removeValue(forKey: key)?.cancel()
            entries[key] = nil
            tried[key] = nil
        }
        revision &+= 1
    }

    func reconcile(_ tickets: [SocialTicket]) {
        let kept = Set(tickets.map(\.id))
        let removed = Set(tried.values).union(pending.keys).subtracting(kept)
        for id in removed { discard(id) }
    }

    /// A read can finish before the user confirms the serving. Expire that
    /// temporary evidence even if the confirmation never comes.
    func collect(for ticket: SocialTicket) -> SocialPosterSamples? {
        guard !ticket.source.isEmpty, ticket.action != .linkOnly, !ticket.isFinished,
              SocialPostLink(ticket.source) != nil else { return nil }
        if let prior = pending[ticket.id] { return prior }
        guard pending.count < 4 else { return nil }
        let bank = SocialPosterSamples()
        let id = ticket.id
        pending[id] = bank
        Task { [weak self, weak bank] in
            try? await Task.sleep(for: .seconds(120))
            guard let self, let bank, self.pending[id] === bank else { return }
            self.pending[id] = nil
        }
        return bank
    }

    private func eligible(_ ticket: SocialTicket, owner: LocalAccountScope, key: Target) -> Bool {
        let store = HomeRecipeWorkspaceStore.shared
        guard SocialImportCenter.shared.owner == owner, store.scope == owner,
              let source = SocialPosterOrigin(ticket: ticket, owner: owner), source.target == key else { return false }
        switch key {
        case .cafe(let id):
            let data = DataManager.shared
            guard data.keepsSocialData(for: owner),
                  let cafe = data.appData.cafes.first(where: { $0.id == id }),
                  cafe.wantToTry || cafe.isFavorite || cafe.visitCount > 0 else { return false }
            return source.matches(key, branch: cafe.appleMapsPlaceID, owner: owner)
        case .recipe(let id):
            guard let recipe = store.workspace.record(id), !recipe.isArchived,
                  let original = recipe.original?.content,
                  ticket.matchesPost(original.sourceURL) else { return false }
            // A linked syrup never gets its own top-level completion. Also
            // refuse a component if another original from that post exists.
            if source.item.kind == .component {
                guard recipe.isComponent, original.template == .component,
                      original.ingredients.allSatisfy({ $0.recipe == nil }) else { return false }
                return !store.workspace.recipes.contains {
                    $0.id != id && ticket.matchesPost($0.original?.content.sourceURL ?? "")
                }
            }
            return !recipe.isComponent && original.template != .component && source.item.kind == .drink
        }
    }

    func filed(_ ticket: SocialTicket, owner: LocalAccountScope) {
        let samples = pending.removeValue(forKey: ticket.id)?.drain() ?? [:]
        guard let origin = SocialPosterOrigin(ticket: ticket, owner: owner),
              eligible(ticket, owner: owner, key: origin.target) else { return }
        let key = origin.target
        let folder = PrivateCoverFiles(root: HomeRecipeWorkspaceStore.shared.directory(owner))
        if let prior = folder.receipt(for: key), prior != ticket.id,
           SocialImportCenter.shared.tickets.contains(where: { $0.id == prior && eligible($0, owner: owner, key: key) }) { return }
        // Grants can only be minted here on a new successful write, or by
        // explicitly checking an older cover in the picker. No library sweep.
        try? folder.enable(ticket.id, for: key)
        revision &+= 1
        guard !samples.isEmpty, folder.choice(for: key) == .automatic else { return }
        load(ticket, key: key, owner: owner, samples: samples)
    }

    private func receipt(_ id: UUID, for key: Target, owner: LocalAccountScope) -> SocialTicket? {
        SocialImportCenter.shared.tickets.first { $0.id == id && eligible($0, owner: owner, key: key) }
    }

    func available(_ key: PrivateCoverTarget, owner: LocalAccountScope) -> SocialTicket? {
        if let current = entries[key], current.owner == owner,
           let source = receipt(current.receipt, for: key, owner: owner) { return source }
        return SocialImportCenter.shared.tickets.first { eligible($0, owner: owner, key: key) }
    }

    func choices(_ key: PrivateCoverTarget, owner: LocalAccountScope) -> [UIImage] {
        guard let current = entries[key], current.owner == owner, current.expires > .now,
              receipt(current.receipt, for: key, owner: owner) != nil else { return [] }
        return current.choices
    }

    func promote(_ image: ObjectIdentifier, for key: PrivateCoverTarget, owner: LocalAccountScope) -> Bool {
        let current = choices(key, owner: owner)
        guard let choice = current.firstIndex(where: { ObjectIdentifier($0) == image }),
              var entry = entries[key] else { return false }
        entry.choices.swapAt(choice, 0)
        entries[key] = entry
        revision &+= 1
        return true
    }

    func isLoading(_ key: PrivateCoverTarget) -> Bool { tasks[key] != nil }

    func request(_ key: PrivateCoverTarget, owner: LocalAccountScope, explicit: Bool = false) {
        guard owner == HomeRecipeWorkspaceStore.shared.scope, owner == SocialImportCenter.shared.owner,
              tasks[key] == nil else { return }
        // Revisions wake the next visible rows as current requests finish.
        // A large library must never start a provider request per visible card.
        if !explicit && (tried[key] != nil || tasks.count >= 3) { return }
        let files = PrivateCoverFiles(root: HomeRecipeWorkspaceStore.shared.directory(owner))
        let candidate = explicit ? available(key, owner: owner) : files.receipt(for: key).flatMap { receipt($0, for: key, owner: owner) }
        guard let ticket = candidate, let link = SocialPostLink(ticket.source),
              !link.isShort || ticket.findings.credit?.valid(for: ticket.source) == true else { return }
        if explicit {
            try? files.enable(ticket.id, for: key)
            entries[key] = nil
        } else if tried[key] == ticket.id || files.choice(for: key) != .automatic { return }
        load(ticket, key: key, owner: owner, samples: [:])
    }

    private func load(_ ticket: SocialTicket, key: Target, owner: LocalAccountScope, samples: [SocialPosterSamples.Slot: Data]) {
        guard tasks[key] == nil else { return }
        let stamp = generation
        tried[key] = ticket.id
        tasks[key] = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.generation == stamp, self.tried[key] == ticket.id, !Task.isCancelled {
                    self.tasks[key] = nil
                    // No usable still in the original read. Allow exactly one
                    // provider preview when the owner next displays this item.
                    if !samples.isEmpty && self.entries[key] == nil { self.tried[key] = nil }
                    self.revision &+= 1
                }
            }
            var available = samples
            if available.isEmpty {
                // Coalesce scrolling. Never add another video or page read
                // to a source already supplying an eligible image.
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled, self.receipt(ticket.id, for: key, owner: owner) != nil,
                      let image = try? await Self.preview(ticket) else { return }
                available[.preview] = image
            }
            guard !Task.isCancelled, self.generation == stamp else { return }
            let data = available
            guard let item = ticket.savedItems.first else { return }
            let worker = Task.detached(priority: .utility) { SocialPosterScore.best(data, item: item) }
            let ranked = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled, self.generation == stamp, !ranked.isEmpty,
                  self.receipt(ticket.id, for: key, owner: owner) != nil else { return }
            if self.entries.count >= 24, let oldest = self.entries.min(by: { $0.value.expires < $1.value.expires }) {
                self.entries[oldest.key] = nil
            }
            let expires = Date.now.addingTimeInterval(180)
            self.entries[key] = Entry(receipt: ticket.id, owner: owner, expires: expires,
                                      choices: ranked.compactMap { UIImage(data: $0) })
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(180))
                guard let self, self.entries[key]?.expires == expires else { return }
                self.entries[key] = nil
                self.revision &+= 1
            }
        }
    }

    @MainActor
    private final class PreviewLoader {
        private let provider = LPMetadataProvider()

        func fetch(_ request: URLRequest) async throws -> LPLinkMetadata {
            try Task.checkCancellation()
            provider.shouldFetchSubresources = true
            provider.timeout = 12
            return try await provider.startFetchingMetadata(for: request)
        }

        func cancel() { provider.cancel() }
    }

    private static func preview(_ ticket: SocialTicket) async throws -> Data {
        guard let link = SocialPostLink(ticket.source) else { throw RecipeImportError.unsupported }
        let loader = PreviewLoader()
        var request = URLRequest(url: link.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpShouldHandleCookies = false
        let meta = try await withTaskCancellationHandler {
            try await loader.fetch(request)
        } onCancel: { Task { @MainActor in loader.cancel() } }
        try Task.checkCancellation()
        guard let original = meta.originalURL, let resolved = meta.url,
              link.acceptsPreview(original: original.absoluteString, resolved: resolved.absoluteString),
              let final = SocialPostLink(resolved.absoluteString), !final.isShort, ticket.postKeys.contains(final.identity),
              let image = meta.imageProvider,
              let bytes = await SocialShareInput.image(image, until: ProcessInfo.processInfo.systemUptime + 4) else {
            throw RecipeImportError.unavailable
        }
        try Task.checkCancellation()
        // Link Presentation can vend a full-size original. Apply the same
        // size and metadata bounds as an already decoded frame.
        return try await Task.detached(priority: .utility) {
            let bank = SocialPosterSamples()
            bank.offer(try RecipeSourceLoader.thumbnail(bytes, size: 768), at: .preview)
            guard let reduced = bank.drain()[.preview] else { throw RecipeImportError.unreadable }
            return reduced
        }.value
    }
}
#endif
