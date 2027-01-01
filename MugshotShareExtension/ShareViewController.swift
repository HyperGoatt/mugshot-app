import ImageIO
import MapKit
import os
import SwiftUI
import UniformTypeIdentifiers
import UIKit

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Color.creamWhite)

        let model = ShareImportViewModel(extensionContext: extensionContext)
        let host = UIHostingController(
            rootView: ShareImportView(model: model) { [weak self] in
                model.cancelWork()
                self?.extensionContext?.completeRequest(returningItems: nil)
            }.onDisappear(perform: model.cancelWork)
        )
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
    }
}

@MainActor
final class ShareImportViewModel: ObservableObject {
    enum State: Equatable {
        case loading
        case searching
        case results
        case noResults
        case searchFailed(String)
        case saved
    }

    #if DEBUG
    @Published var check: (SocialShareInput, SocialShareCheck.Session)?
    @Published var social: SocialTicket?
    private(set) var postRequest: SocialPostRequest?
    private(set) var queued: SocialShareHandoff?
    private var queuedInput: SocialShareInput?
    @Published private(set) var pendingCorrection: SocialTicket?
    private(set) var socialCover: Data?
    @Published var unavailable: String?
    private var movie: NSItemProvider?
    #endif
    @Published var route: RecipeShareDestination?
    @Published var recipe = RecipeImport()
    private(set) var importOwner: String?
    private var placeInput: (URL?, String?, String?)?
    @Published var query = ""
    @Published var results: [MKMapItem] = []
    @Published var selected: MKMapItem?
    @Published var wantToTry = true
    @Published var selectedListID: UUID?
    @Published var note = ""
    @Published var state: State = .loading

    let eligibleLists = ExtensionImportStore.eligibleLists()
    private(set) var source: ExtensionPlaceImportSource = .text
    private weak var extensionContext: NSExtensionContext?
    private var loadTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "co.mugshot.app.share",
        category: "AppleMapsSearch"
    )

    init(extensionContext: NSExtensionContext?) {
        self.extensionContext = extensionContext
        loadTask = Task { await loadSharedClue() }
    }

    func cancelWork() {
        loadTask?.cancel()
        searchTask?.cancel()
    }

    func search() {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            state = .noResults
            results = []
            return
        }
        state = .searching
        searchTask = Task {
            do {
                let response = try await searchAppleMaps(query: trimmed)
                try Task.checkCancellation()
                var seen = Set<String>()
                results = response.mapItems.compactMap { item in
                    guard let identifier = item.identifier?.rawValue,
                          seen.insert(identifier).inserted else { return nil }
                    return item
                }
                .prefix(12)
                .map { $0 }
                state = results.isEmpty ? .noResults : .results
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                let nsError = error as NSError
                logger.error(
                    "Apple Maps search failed: domain=\(nsError.domain, privacy: .public) code=\(nsError.code, privacy: .public)"
                )
                results = []
                state = .searchFailed(Self.searchFailureMessage(for: error))
            }
        }
    }

    /// Google Maps often shares a place name plus a complete street address. An
    /// exact cafe-only request can reject valid mixed-category places (for
    /// example, a coffee and wine bar), so retry with Apple's broader point-of-
    /// interest search before surfacing an error.
    private func searchAppleMaps(query: String) async throws -> MKLocalSearch.Response {
        do {
            let response = try await performSearch(query: query, cafeOnly: true)
            guard response.mapItems.isEmpty else { return response }
            logger.notice("Cafe-only Apple Maps search returned no results; retrying broadly")
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if (error as? MKError)?.code == .loadingThrottled {
                try await Task.sleep(nanoseconds: 500_000_000)
            }
            logger.notice("Retrying Apple Maps search without the cafe-only filter")
        }
        return try await performSearch(query: query, cafeOnly: false)
    }

    private func performSearch(
        query: String,
        cafeOnly: Bool
    ) async throws -> MKLocalSearch.Response {
        try Task.checkCancellation()
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if cafeOnly {
            request.resultTypes = [.pointOfInterest]
            request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.cafe])
        } else {
            request.resultTypes = [.pointOfInterest, .address]
        }
        let search = MKLocalSearch(request: request)
        return try await withTaskCancellationHandler {
            try await search.start()
        } onCancel: {
            Task { @MainActor in search.cancel() }
        }
    }

    private static func searchFailureMessage(for error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain,
           nsError.code == NSURLErrorNotConnectedToInternet {
            return "Apple Maps search needs a connection. Check your network and try again."
        }
        if let mapError = error as? MKError {
            switch mapError.code {
            case .loadingThrottled:
                return "Apple Maps is receiving too many searches right now. Wait a moment and try again."
            case .placemarkNotFound:
                return "Apple Maps couldn't find that place. Try searching with just the cafe name and city."
            case .serverFailure:
                return "Apple Maps couldn't complete the search right now. Try again in a moment."
            default:
                break
            }
        }
        return "Apple Maps couldn't complete the search. Try the cafe name and city, then search again."
    }

    func choose(_ item: MKMapItem) {
        selected = item
    }

    func save() throws {
        guard let selected,
              let appleID = selected.identifier?.rawValue,
              let name = selected.name else { return }
        let coordinate = selected.placemark.coordinate
        let selectedList = eligibleLists.first { $0.id == selectedListID }
        let command = ExtensionPendingPlaceImport(
            commandID: UUID(),
            appleMapsPlaceID: appleID,
            name: name,
            address: selected.placemark.title,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            phoneNumber: selected.phoneNumber,
            websiteURL: selected.url?.absoluteString,
            source: source,
            wantToTry: wantToTry,
            destinationListID: selectedList?.id,
            destinationListTitle: selectedList?.title,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note,
            accountContext: selectedList?.accountID ?? eligibleLists.first?.accountID,
            retryState: "queued",
            createdAt: Date()
        )
        try ExtensionImportStore.append(command)
        state = .saved
    }

    private static func screenshotData(_ provider: NSItemProvider) async -> Data? {
        // Request a concrete file before generic public.image. Some hosts offer
        // a UIKit image object instead of encoded image bytes for that type.
        let concrete = provider.registeredTypeIdentifiers.filter {
            $0 != UTType.image.identifier && UTType($0)?.conforms(to: .image) == true
        }
        for type in Array(concrete.prefix(3)) + [UTType.image.identifier] {
            let result: (data: Data?, oversized: Bool) = await withCheckedContinuation { continuation in
                provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                    guard let url, let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                          size > 0 else {
                        continuation.resume(returning: (nil, false))
                        return
                    }
                    guard size <= RecipeSourceLoader.imageLimit else {
                        continuation.resume(returning: (nil, true))
                        return
                    }
                    continuation.resume(returning: (try? Data(contentsOf: url), false))
                }
            }
            if result.oversized { return nil }
            if let bytes = result.data, bytes.count <= RecipeSourceLoader.imageLimit,
               let source = CGImageSourceCreateWithData(bytes as CFData, nil),
               CGImageSourceGetCount(source) > 0, CGImageSourceGetType(source) != nil { return bytes }
        }
        guard let image = try? await provider.loadItem(forTypeIdentifier: UTType.image.identifier) as? UIImage,
              let cg = image.cgImage, cg.width <= 8192, cg.height <= 8192, cg.width * cg.height <= 16_000_000,
              let resized = await image.byPreparingThumbnail(ofSize: CGSize(width: 2048, height: 2048)),
              let data = resized.jpegData(compressionQuality: 0.92),
              data.count <= RecipeSourceLoader.imageLimit else { return nil }
        return data
    }

    private func loadSharedClue() async {
        #if DEBUG
        let session = SocialShareCheck.shared?.active()
        let inbox = RecipeInbox.shared
        let ownerAtStart = session == nil ? (try? inbox?.activeOwner()) : nil
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let input = await SocialShareInput.read(items, quickReceipt: session == nil && SocialDeviceReader.enabled)
        guard !Task.isCancelled else { return }
        if let session {
            check = (input, session)
            return
        }
        importOwner = try? inbox?.activeOwner()
        if input.observation.multipleLinks {
            unavailable = "Share one post at a time so the details stay together."
            return
        }
        if input.needsURLRetry {
            unavailable = "We couldn’t open the shared link. Please share it again."
            return
        }
        if input.link != nil || !input.movies.isEmpty || input.images.count > 1 {
            guard let owner = importOwner, owner == ownerAtStart, let inbox else {
                unavailable = inbox?.sharesPaused == true ? "Sharing is paused. Your saved items are safe." :
                    "Open Mugshot first, then share this post again."
                return
            }
            await prepareSocial(input, owner: owner, inbox: inbox)
            return
        }
        let sharedURL = input.firstURL
        let texts = input.texts
        let screenshot = input.images.first
        let suggestedName = input.suggestedName
        #else
        var sharedURL: URL?
        var texts: [String] = []
        var screenshot: NSItemProvider?
        let inbox = RecipeInbox.shared
        importOwner = try? inbox?.activeOwner()
        var suggestedName: String?

        for item in extensionContext?.inputItems.compactMap({ $0 as? NSExtensionItem }) ?? [] {
            if let text = item.attributedContentText?.string, !text.isEmpty, texts.count < 8, !texts.contains(text) {
                texts.append(String(text.prefix(RecipeReader.limit)))
            }
            for provider in item.attachments ?? [] {
                if suggestedName == nil { suggestedName = provider.suggestedName }
                if sharedURL == nil,
                   provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let value = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier),
                   let url = (value as? URL) ?? (value as? String).flatMap(URL.init(string:)),
                   !url.isFileURL {
                    sharedURL = url
                }
                if screenshot == nil, provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    screenshot = provider
                }
                if texts.count < 8, provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                   let value = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) {
                    let data = (value as? Data).flatMap { String(data: $0.prefix(RecipeReader.limit), encoding: .utf8) }
                    if let text = (value as? String) ?? (value as? NSAttributedString)?.string ?? data,
                       !text.isEmpty, !texts.contains(text) { texts.append(String(text.prefix(RecipeReader.limit))) }
                }
            }
        }

        #endif
        var sharedText = texts.joined(separator: "\n")
        let imageOnly = screenshot != nil && sharedURL == nil
        placeInput = (sharedURL, sharedText, suggestedName)
        recipe = RecipeReader.read(sharedText, source: sharedURL?.absoluteString ?? "")
        let initial = RecipeShareDestination.decide(recipe, offeredURL: sharedURL, screenshot: imageOnly)
        guard inbox?.sharesPaused == false else {
            importOwner = nil
            route = initial.whenPaused(hasImage: imageOnly)
            if route == .place { await loadPlace() }
            return
        }
        if let screenshot, importOwner != nil, initial != .place, !recipe.hasEvidence,
           let imageData = await Self.screenshotData(screenshot),
           let recognized = try? await RecipeSourceLoader.text(in: imageData) {
            sharedText = [sharedText, recognized].filter { !$0.isEmpty }.joined(separator: "\n")
            recipe = RecipeReader.read(sharedText, source: sharedURL?.absoluteString ?? "")
            recipe.warnings.append("Check the amounts and line breaks from the screenshot.")
        }
        route = RecipeShareDestination.decide(recipe, offeredURL: sharedURL, screenshot: imageOnly)
        if route == .place { await loadPlace() }
    }

    #if DEBUG
    private func prepareSocial(_ input: SocialShareInput, owner: String, inbox: RecipeInbox) async {
        let source = input.link?.url.absoluteString ?? ""
        let caption = input.caption
        placeInput = (input.link?.url, nil, nil)
        var previous: SocialTicket?
        if let link = input.link {
            previous = try? await Task.detached(priority: .userInitiated) {
                try inbox.sharedPost(owner: owner, link: link)
            }.value
            guard !Task.isCancelled, (try? inbox.activeOwner()) == owner else {
                unavailable = "Open Mugshot to check your account, then share again."
                return
            }
            // A bookmark may be upgraded by a richer share. Existing edits
            // and receipts take priority over re-reading the same media.
            if let previous, previous.media == nil, previous.cafeRetry == nil {
                let repeatShare = SocialShareHandoff(previous, originated: nil)
                if repeatShare.canContinue || !previous.confirmed.isEmpty {
                    // Reuse this owner's revision and, if applicable, its job.
                    // Never give a repeat share Undo over the original.
                    queued = repeatShare
                    social = previous
                    return
                }
            }
            if let previous, previous.action != .linkOnly {
                if SocialDeviceReader.enabled, let offered = input.freshPost(),
                   let retry = previous.cafeRetry, retry.source == offered.link.url.absoluteString,
                   let request = SocialPostRequest(retry, inbox: inbox, directShare: true, host: offered.host) {
                    postRequest = request
                    social = request.applyingSenderChecks(to: retry)
                    return
                }
                // A repeat already has a durable receipt. Show it immediately,
                // even when its optional correction needs thumbnail OCR.
                recipe = previous.findings.recipes.first ?? RecipeImport(source: source)
                social = previous
                if SocialDeviceReader.enabled, previous.media == .preview {
                    do {
                        let correction = try await input.repeatCorrection(for: previous, owner: owner, inbox: inbox)
                        guard !Task.isCancelled, (try? inbox.activeOwner()) == owner else {
                            throw RecipeImportError.changedAccount
                        }
                        pendingCorrection = correction
                        if correction == nil, previous.readOnDevice == true {
                            queued = SocialShareHandoff(previous, originated: nil)
                        }
                    } catch {
                        guard !Task.isCancelled else { return }
                        unavailable = "Open Saved in Mugshot to see the latest details for this post."
                        return
                    }
                }
                return
            }
        }
        if previous == nil, SocialDeviceReader.enabled,
           let direct = input.freshPost(evidence: [input.titleEvidence].compactMap({ $0 })) {
            do {
                let handoff = try SocialShareHandoff.begin(direct.link, host: direct.host, owner: owner, inbox: inbox)
                queuedInput = input
                queued = handoff
                social = handoff.ticket
            } catch {
                guard !Task.isCancelled else { return }
                unavailable = "Couldn’t add this post to Imports. Open Mugshot and try sharing again."
            }
            return
        }
        var supplementary: [SocialEvidence] = []
        var incomplete = input.observation.incomplete
        movie = input.movies.first
        if movie == nil {
            let deadline = ProcessInfo.processInfo.systemUptime + 8
            for (index, provider) in input.images.prefix(10).enumerated() {
                guard !Task.isCancelled else { return }
                if let bytes = await SocialShareInput.image(provider, until: deadline) {
                    if index == 0 { setSocialCover(bytes) }
                    guard let text = try? await RecipeSourceLoader.text(in: bytes), !text.recipeTrim.isEmpty else {
                        incomplete = true
                        continue
                    }
                    supplementary.append(.init(kind: .slide, position: index + 1, text: text))
                } else { incomplete = true }
            }
        }
        if let label = input.titleEvidence {
            supplementary.append(label)
            incomplete = true
        }
        var findings = await Task.detached(priority: .userInitiated) { [supplementary, incomplete] in
            SocialHostEvidence(caption: caption, evidence: supplementary, incomplete: incomplete).read(source: source)
        }.value
        // The host can name one stop in a longer tour, or provide part of a
        // recipe. Keep that evidence in this share while the device checks
        // the same post. The paired reader retains its link-only behavior.
        guard !Task.isCancelled, (try? inbox.activeOwner()) == owner else {
            unavailable = "Open Mugshot to check your account, then share again."
            return
        }
        let direct = SocialDeviceReader.enabled ? input.freshPost(evidence: supplementary, incomplete: incomplete) : nil
        let paired = !SocialDeviceReader.enabled && findings.isEmpty && movie == nil &&
            !input.observation.incomplete && !source.isEmpty
        if direct?.link.url.absoluteString == source || paired {
            let fresh = SocialTicket(owner: owner, source: source, findings: .init())
            let offered = previous.flatMap { $0.source == source ? $0 : nil } ?? fresh
            if let request = SocialPostRequest(offered, inbox: inbox, directShare: true, host: direct?.host),
               request.onDevice || request.sharedSession != nil {
                recipe = findings.recipes.first ?? RecipeReader.read(caption, source: source)
                postRequest = request
                social = request.applyingSenderChecks(to: offered)
                return
            }
        }
        if findings.isEmpty, let bytes = await input.hostPreview() {
            setSocialCover(bytes)
            if let text = try? await RecipeSourceLoader.text(in: bytes) {
                findings = await Task.detached(priority: .userInitiated) {
                    SocialReader.read(source: source, caption: caption,
                                      supplemental: [.init(kind: .slide, position: 1, text: text)])
                }.value
                SocialReader.rejections(caption, supplementary).apply(to: &findings)
                incomplete = true
            }
        }
        guard !Task.isCancelled, (try? inbox.activeOwner()) == owner else {
            unavailable = "Open Mugshot to check your account, then share again."
            return
        }
        findings.incomplete = findings.incomplete || incomplete
        recipe = findings.recipes.first ?? RecipeReader.read(caption, source: source)
        var ticket = SocialTicket(owner: owner, source: source, findings: findings)
        ticket.inheritBookmark(previous)
        ticket.needsLookup = !findings.cafes.isEmpty
        if movie != nil { ticket.media = .movie }
        let offered = (findings.isEmpty && movie == nil) ? previous ?? ticket : ticket
        if offered.canCheckLink, !incomplete {
            postRequest = SocialPostRequest(offered, inbox: inbox)
        }
        social = offered
    }

    /// A thumbnail can take seconds to arrive. Fetch it only after Done
    /// and Undo are available. Limit evidence to this URL provider.
    func queuedRequest() async throws -> SocialPostRequest {
        guard let queued, let input = queuedInput, let inbox = RecipeInbox.shared,
              try inbox.activeOwner() == queued.ticket.owner else { throw RecipeImportError.changedAccount }
        var evidence = [input.titleEvidence].compactMap { $0 }
        var incomplete = input.observation.incomplete
        if let provider = input.images.first {
            let deadline = ProcessInfo.processInfo.systemUptime + 2.5
            if let bytes = await SocialShareInput.image(provider, until: deadline),
               let text = try? await RecipeSourceLoader.text(in: bytes), !text.recipeTrim.isEmpty,
               text.utf8.count <= 3200 {
                evidence.append(.init(kind: .slide, position: 1, text: text))
            } else { incomplete = true }
        }
        try Task.checkCancellation()
        guard let direct = input.freshPost(evidence: evidence, incomplete: incomplete),
              direct.link.url.absoluteString == queued.ticket.source else { throw RecipeImportError.unreadable }
        let fresh = SocialTicket(owner: queued.ticket.owner, source: queued.ticket.source, findings: .init())
        guard let request = SocialPostRequest(fresh, inbox: inbox, directShare: true, host: direct.host),
              request.onDevice else { throw RecipeImportError.changedAccount }
        return request
    }

    // Keep only a small re-encoded thumbnail in the lifetime of this sheet.
    private func setSocialCover(_ data: Data) {
        guard let image = try? RecipeSourceLoader.thumbnail(data, size: 256) else { return }
        socialCover = UIImage(cgImage: image).jpegData(compressionQuality: 0.82)
    }

    func saveSocial(_ ticket: SocialTicket) async throws -> SocialTicket {
        guard let inbox = RecipeInbox.shared, ticket.owner == importOwner else { throw RecipeImportError.changedAccount }
        guard !ticket.awaitingAssist else { throw RecipeImportError.unavailable }
        if ticket.revision > 0 { return try inbox.replaceSocial(ticket) }
        if ticket.media == .movie {
            guard let movie else { throw RecipeImportError.unreadable }
            let file = try await SocialMovieInput.read(movie)
            defer { try? FileManager.default.removeItem(at: file) }
            try Task.checkCancellation()
            return try inbox.submitSocial(ticket, movie: file)
        }
        return try inbox.submitSocial(ticket)
    }
    #endif

    func choosePlace() {
        route = .place
        loadTask?.cancel()
        loadTask = Task { await loadPlace() }
    }

    private func loadPlace() async {
        guard !Task.isCancelled, let (sharedURL, sharedText, suggestedName) = placeInput else { return }
        let clue = await SharedPlaceClueExtractor.clue(
            url: sharedURL,
            text: sharedText,
            suggestedName: suggestedName
        )
        guard !Task.isCancelled else { return }
        query = clue.query
        source = clue.source
        if query.isEmpty {
            state = .noResults
        } else {
            search()
        }
    }
}

private struct ShareImportView: View {
    @ObservedObject var model: ShareImportViewModel
    let onFinished: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var editing: Field?
    @AccessibilityFocusState private var readingError: Bool
    @State private var incompletePlace = false
    @State private var editingLargeQuery = false
    #if DEBUG
    @State private var hostActive = true
    #endif

    private enum Field { case search, note }
    private enum Anchor { case searchError, save }

    private var title: String {
        if model.state == .saved { return "Cafe import" }
        return model.selected == nil ? "Find a cafe" : "Save cafe"
    }

    var body: some View {
        #if DEBUG
        shareContent
            .environment(\.socialHostActive, hostActive)
            .onReceive(NotificationCenter.default.publisher(for: .NSExtensionHostWillResignActive)) { _ in hostActive = false }
            .onReceive(NotificationCenter.default.publisher(for: .NSExtensionHostDidBecomeActive)) { _ in hostActive = true }
        #else
        content
        #endif
    }

    #if DEBUG
    @ViewBuilder private var shareContent: some View {
        if let (input, session) = model.check {
            SocialShareCheckView(input: input, session: session, close: onFinished)
        } else if let message = model.unavailable {
            VStack(spacing: 16) {
                Text(message).multilineTextAlignment(.center)
                Button("Done", action: onFinished).buttonStyle(RecipeActionStyle())
            }.padding(20).background(Color.creamWhite)
        } else if let queued = model.queued, let inbox = RecipeInbox.shared {
            SocialQueuedShareView(handoff: queued, inbox: inbox, request: model.queuedRequest, close: onFinished)
        } else if let ticket = model.social {
            SocialReviewView(ticket: ticket, inExtension: true, cover: model.socialCover, request: model.postRequest,
                             pendingCorrection: model.pendingCorrection, save: model.saveSocial, close: onFinished,
                             addRecipe: { _ in model.route = .recipe; model.social = nil })
        } else {
            content
        }
    }
    #endif

    @ViewBuilder
    private var content: some View {
        switch model.route {
        case .none:
            VStack(spacing: 14) {
                #if DEBUG
                SocialMugsy(moment: .opening).frame(width: 190, height: 190)
                Text("Mugshot").font(.system(.title2, design: .serif, weight: .bold))
                Text("Finding the details…")
                #else
                ProgressView("Opening in Mugshot…")
                #endif
                Button("Cancel", action: onFinished).frame(minHeight: 44)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(Color.espressoBrown).background(Color.creamWhite.ignoresSafeArea())
        case .place: placePicker
        case .ask:
            VStack(spacing: 14) {
                Text("What would you like to save?").font(.system(.title2, design: .serif, weight: .bold))
                Button { model.route = .recipe } label: {
                    Label("Save a recipe", systemImage: "book.closed")
                }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("share.recipe")
                Button(action: model.choosePlace) {
                    Label("Save a cafe", systemImage: "mappin.and.ellipse")
                }.buttonStyle(RecipeActionStyle(primary: false)).accessibilityIdentifier("share.cafe")
                Button("Cancel", action: onFinished).frame(minHeight: 44)
            }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(Color.espressoBrown).background(Color.creamWhite.ignoresSafeArea())
        case .recipe:
            if let owner = model.importOwner {
                RecipeImportReview(model.recipe, inExtension: true, onSave: { draft, confirmed in
                    guard let inbox = RecipeInbox.shared else { throw RecipeImportError.unavailable }
                    try inbox.put(.init(draft: draft, owner: owner, confirmed: confirmed), fromShare: true)
                }, onClose: onFinished, switchToCafe: model.choosePlace)
            } else {
                VStack(spacing: 16) {
                    Text(RecipeInbox.shared?.sharesPaused == true ? "Recipe sharing is paused. Your saved recipes are safe." :
                         "Open Mugshot first, then share the recipe again.")
                    Button("Done", action: onFinished).buttonStyle(RecipeActionStyle())
                    Button("Find a cafe instead", action: model.choosePlace).frame(minHeight: 44)
                }.padding()
            }
        }
    }

    private var placePicker: some View {
        NavigationStack {
            Group {
                if model.state == .saved {
                    queued
                } else if let selected = model.selected {
                    review(selected)
                } else {
                    searchResults
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(Color.espressoBrown)
            .background(Color.creamWhite.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.state != .saved {
                    MugshotToolbarAction(placement: .cancellationAction) {
                        Button("Cancel", action: onFinished)
                    }
                }
                if model.importOwner != nil && model.state != .saved && model.state != .loading && editing == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Recipe") { model.route = .recipe }
                    }
                }
                if editing != nil {
                    MugshotToolbarAction(placement: .confirmationAction) {
                        Button("Done") { editing = nil }
                            .fontWeight(.semibold)
                            .accessibilityHint("Dismisses the keyboard")
                    }
                }
            }
        }
        .tint(.mugshotSageText)
        .preferredColorScheme(.light)
    }

    private var searchResults: some View {
        ScrollViewReader { reader in
            searchContent
                .onChange(of: model.state, initial: true) { _, state in
                    if case .searchFailed = state {
                        reader.scrollTo(Anchor.searchError, anchor: .bottom)
                        readingError = true
                    }
                }
        }
    }

    private var searchContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Search Apple Maps")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                let layout = textSize >= .xxLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    searchField
                    Button(action: search) {
                        Text("Search").fontWeight(.semibold)
                            .foregroundStyle(Color.mugshotSageText)
                            .frame(minWidth: 60, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                switch model.state {
                case .loading, .searching:
                    ProgressView(model.state == .loading ? "Reading shared place…" : "Searching Apple Maps…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                case .searchFailed(let message):
                    feedback("Search failed", message: message, symbol: "mappin.slash")
                        .accessibilityElement(children: .combine)
                        .accessibilityFocused($readingError)
                    primaryAction("Try again", action: search)
                        .padding(.bottom, 12)
                        .id(Anchor.searchError)
                case .noResults:
                    feedback(
                        model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "Which cafe?" : "No matching cafes",
                        message: "Try the cafe name and city. Choose the Apple Maps result you recognize.",
                        symbol: "mappin.and.ellipse"
                    )
                case .results:
                    Text("Choose a place")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.roastBrown)
                    ForEach(model.results, id: \.self) { item in
                        Divider()
                        Button {
                            editing = nil
                            model.choose(item)
                        } label: {
                            HStack(spacing: 12) {
                                place(item, selected: false)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(Color.mugshotSageText)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Reviews the cafe before saving")
                    }
                case .saved:
                    EmptyView()
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var searchField: some View {
        let prompt = "Cafe name or address"
        // The single-line editor keeps the native Search key. At large
        // sizes a wrapped value provides one tap to edit the full query.
        return Group {
            if textSize.isAccessibilitySize && !editingLargeQuery {
                Button {
                    editingLargeQuery = true
                } label: {
                    Text(model.query.isEmpty ? prompt : model.query)
                        .foregroundStyle(model.query.isEmpty ? Color.roastBrown : Color.espressoBrown)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(model.query.isEmpty ? prompt : model.query)
                .accessibilityHint("Edits the cafe name or address")
            } else {
                TextField(prompt, text: $model.query, prompt: Text(prompt).foregroundStyle(Color.roastBrown))
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .focused($editing, equals: .search)
                    .onSubmit(search)
                    .onAppear { if editingLargeQuery { editing = .search } }
            }
        }
        .accessibilityLabel("Search Apple Maps")
        .accessibilityIdentifier("placeImport.search")
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.mugshotSageText, lineWidth: editing == .search ? 2 : 1)
        }
        .contentShape(Rectangle())
        .onChange(of: editing) { _, field in
            if field != .search { editingLargeQuery = false }
        }
    }

    private func search() {
        editing = nil
        model.search()
    }

    private func place(_ item: MKMapItem, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(item.name ?? "Cafe")
                .font(selected ? .system(.title2, design: .serif) : .headline)
                .tracking(selected ? -0.2 : 0)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.placemark.title ?? "Apple Maps place")
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var selectedList: ExtensionCafeListCacheEntry? {
        model.eligibleLists.first { $0.id == model.selectedListID }
    }

    private var hasDestination: Bool {
        model.wantToTry || model.selectedListID != nil
    }

    private var importError: String? {
        guard model.selected != nil, case .searchFailed(let message) = model.state else { return nil }
        return message
    }

    private func review(_ item: MKMapItem) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        place(item, selected: true)
                        Button(action: chooseAnother) {
                            Text("Choose a different result")
                                .font(.subheadline.weight(.medium))
                                .multilineTextAlignment(.leading)
                                .foregroundStyle(Color.mugshotSageText)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Divider()
                    Toggle("Want to Try", isOn: $model.wantToTry)
                        .frame(minHeight: 44)
                    if !model.eligibleLists.isEmpty {
                        listSelection
                    }
                    if !hasDestination {
                        Text(model.eligibleLists.isEmpty
                             ? "Turn on Want to Try to save this cafe."
                             : "Choose a list or turn on Want to Try to continue.")
                            .font(.subheadline)
                            .foregroundStyle(Color.roastBrown)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Private note (optional)", systemImage: "lock")
                            .font(.subheadline.weight(.medium))
                            .accessibilityHidden(true)
                        TextField(
                            "What caught your eye?",
                            text: $model.note,
                            prompt: Text("What caught your eye?").foregroundStyle(Color.roastBrown),
                            axis: .vertical
                        )
                            .textFieldStyle(.plain)
                            .focused($editing, equals: .note)
                            .lineLimit(2 ... 4)
                            .padding(12)
                            .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color.mugshotSageText, lineWidth: editing == .note ? 2 : 1)
                            }
                            .accessibilityLabel("Private note (optional)")
                            .accessibilityIdentifier("placeImport.note")
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        if let importError {
                            Label(importError, systemImage: "exclamationmark.circle")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.roastBrown)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("placeImport.saveError")
                                .accessibilityFocused($readingError)
                        }
                        if incompletePlace {
                            primaryAction("Choose another cafe", action: chooseAnother)
                        } else {
                            primaryAction(importError == nil ? "Save to Mugshot" : "Try again", enabled: hasDestination) {
                                editing = nil
                                save()
                            }
                            .accessibilityIdentifier("placeImport.save")
                        }
                    }
                    .id(Anchor.save)
                    .animation(nil, value: importError)
                }
                .frame(maxWidth: 620, alignment: .leading)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaPadding(.bottom, editing == .note ? 20 : 0)
            .onChange(of: importError, initial: true) { _, message in
                if message != nil {
                    reader.scrollTo(Anchor.save, anchor: .center)
                    readingError = true
                }
            }
        }
    }

    private var listSelection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                Picker("Add to list", selection: $model.selectedListID) {
                    Text("No list").tag(UUID?.none)
                    ForEach(model.eligibleLists) { list in
                        Text(list.title).tag(Optional(list.id))
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Add to list").foregroundStyle(Color.espressoBrown)
                        Text(selectedList?.title ?? "No list")
                            .font(.subheadline.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").accessibilityHidden(true)
                }
                .contentShape(Rectangle())
                .multilineTextAlignment(.leading)
                .foregroundStyle(Color.mugshotSageText)
                .frame(minHeight: 44)
            }
            .accessibilityLabel("Add to list")
            .accessibilityValue(selectedList?.title ?? "No list")
            if selectedList != nil {
                Text("Adding this cafe shares it with people who can view the list. Your note stays private.")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
            }
        }
    }

    private func chooseAnother() {
        editing = nil
        incompletePlace = false
        if importError != nil { model.state = .results }
        model.selected = nil
    }

    private func save() {
        guard model.state != .saved, hasDestination else { return }
        do {
            try model.save()
            if model.state != .saved {
                incompletePlace = true
                model.state = .searchFailed("This place is missing Apple Maps details. Choose a different result.")
            }
        } catch {
            model.state = .searchFailed("Mugshot couldn’t save this request. Your choices are still here.")
        }
    }

    private var queued: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                feedback(
                    "Ready to import",
                    message: "The request is on this device. Open Mugshot to finish adding the cafe.",
                    symbol: "clock"
                )
                if let cafe = model.selected {
                    place(cafe, selected: false)
                }
                if let selectedList {
                    Text("Use the account that can edit \(selectedList.title).")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                }
                primaryAction("Done", action: onFinished)
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }

    private func feedback(_ title: String, message: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !textSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.system(textSize.isAccessibilitySize ? .title2 : .title, design: .serif))
                .tracking(-0.2)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 12)
    }

    private func primaryAction(_ title: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(enabled ? Color.foamWhite : Color.roastBrown)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(enabled ? Color.mugshotSageText : Color.sandBeige,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
