import Foundation
import Combine

@MainActor
final class RecipeInboxCoordinator: ObservableObject {
    static let shared: RecipeInboxCoordinator = {
        #if DEBUG && targetEnvironment(simulator)
        // Ordinary UI tests use their own queue. Only the extension integration
        // tests intentionally share the group container across processes.
        let prefix = "--ui-testing-recipe-inbox="
        if MugshotLaunchEnvironment.isUITesting,
           let value = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }),
           let key = UUID(uuidString: String(value.dropFirst(prefix.count))) {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("RecipeInbox-" + key.uuidString)
            return RecipeInboxCoordinator(inbox: RecipeInbox(root: root))
        }
        #endif
        return RecipeInboxCoordinator()
    }()
    @Published private(set) var pending: [RecipeInboxEntry] = []
    @Published private(set) var issue: String?
    @Published private(set) var lastSaved: UUID?
    private var owner: LocalAccountScope?
    private var generation = UUID()
    private let inbox: RecipeInbox?
    #if DEBUG
    var socialInbox: RecipeInbox? { inbox }
    private var pendingActivation: UUID?
    #endif
    private let storage: HomeRecipeWorkspaceStore

    init(inbox: RecipeInbox? = .shared, store: HomeRecipeWorkspaceStore? = nil) {
        self.inbox = inbox
        storage = store ?? .shared
    }

    func activate(_ scope: LocalAccountScope?) {
        #if DEBUG
        // A scene transition can arrive synchronously inside a cafe or
        // recipe save. Finish the receipt before locking the inbox again.
        // A newer account transition supersedes any deferred activation.
        pendingActivation = nil
        if inbox?.coordinatingHere == true {
            let id = UUID()
            pendingActivation = id
            Task { @MainActor [weak self] in
                guard let self, self.pendingActivation == id else { return }
                self.activate(scope)
            }
            return
        }
        #endif
        let next = RoadmapFeatureFlags.libraryEnabled ? scope : nil
        if owner != next {
            owner = next
            pending = []
            lastSaved = nil
            issue = nil
        }
        generation = UUID()
        do { try inbox?.activate(next?.defaultsComponent, sharesEnabled: RoadmapFeatureFlags.shareEnabled) }
        catch {
            #if DEBUG
            if self === RecipeInboxCoordinator.shared { SocialImportCenter.shared.activate(nil) }
            #endif
            issue = error.localizedDescription
            return
        }
        if let next { storage.activate(next) }
        #if DEBUG
        if self === RecipeInboxCoordinator.shared {
            SocialImportCenter.shared.activate(RoadmapFeatureFlags.shareEnabled ? next : nil)
        }
        #endif
        guard next != nil else { return }
        refresh()
    }

    func refresh() {
        guard let inbox, let owner, storage.scope == owner, RoadmapFeatureFlags.libraryEnabled else { return }
        let request = UUID()
        generation = request
        Task {
            do {
                let report = try await Task.detached(priority: .utility) {
                    try inbox.report(for: owner.defaultsComponent)
                }.value
                guard generation == request, self.owner == owner, storage.scope == owner else { return }
                var review: [RecipeInboxEntry] = []
                var saved = false
                issue = report.unreadable == 0 ? nil : "Some shared recipes couldn’t be opened. They’re still on this device."
                for item in report.entries.reversed() {
                    guard item.confirmed else { review.append(item); continue }
                    do {
                        let id = try storage.accept(item.draft, owner: owner)
                        try inbox.acknowledge(item.id, owner: owner.defaultsComponent)
                        lastSaved = id
                        saved = true
                    } catch {
                        review.append(item)
                        issue = error.localizedDescription
                    }
                }
                pending = Array(review.reversed())
                if saved, owner.userID != nil { await storage.synchronize() }
            } catch {
                guard generation == request, self.owner == owner else { return }
                issue = "Couldn’t open the shared recipes. Try again."
            }
        }
    }

    func complete(_ draft: RecipeImport, confirmed: Bool, owner: LocalAccountScope,
                  updating: HomeRecipeReference? = nil) throws {
        guard self.owner == owner, storage.scope == owner else { throw RecipeImportError.changedAccount }
        generation = UUID()
        if confirmed {
            lastSaved = try storage.accept(draft, owner: owner, updating: updating)
            if pending.contains(where: { $0.id == draft.id }) {
                try inbox?.acknowledge(draft.id, owner: owner.defaultsComponent)
                pending.removeAll { $0.id == draft.id }
            }
            issue = nil
            if owner.userID != nil { Task { if self.owner == owner { await storage.synchronize() } } }
        } else {
            guard let inbox else { throw RecipeImportError.unavailable }
            let entry = RecipeInboxEntry(draft: draft, owner: owner.defaultsComponent)
            try inbox.put(entry)
            pending.removeAll { $0.id == draft.id }
            pending.insert(entry, at: 0)
        }
        refresh()
    }

    func discard(_ entry: RecipeInboxEntry) throws {
        guard let owner, let inbox, owner.defaultsComponent == entry.owner else { throw RecipeImportError.changedAccount }
        try inbox.acknowledge(entry.id, owner: entry.owner)
        pending.removeAll { $0.id == entry.id }
        refresh()
    }
}
