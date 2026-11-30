import Combine
import Foundation

/// Two owner choices, one atomic server update. Delivery rules remain private
/// backend policy; the UI only presents confirmed account preferences.
@MainActor
final class NotificationGroupsCoordinator: ObservableObject {
    static let shared = NotificationGroupsCoordinator()

    @Published private(set) var accountID: UUID?
    @Published private(set) var preferences = NotificationGroupsPreferences()
    @Published private(set) var backendAvailable = false
    @Published private(set) var isLoading = false
    @Published private(set) var isSaving = false
    @Published private(set) var errorMessage: String?

    private let makeService: @MainActor (UUID) throws -> any NotificationGroupsServicing
    private let reconcile: @MainActor (UUID, NotificationGroupsPreferences) async -> Void
    private let requestPermission: @MainActor (UUID) async -> Void
    private let timezoneName: @MainActor () -> String
    private var service: (any NotificationGroupsServicing)?
    private var generation = UUID()
    private var loadID = UUID()
    private var saveID: UUID?
    private var pending: Mutation?

    private struct Mutation {
        let group: NotificationGroup
        let enabled: Bool
        let expectedRevision: Int
        let requestID: UUID
        let timezoneName: String
    }

    init(
        makeService: @escaping @MainActor (UUID) throws -> any NotificationGroupsServicing = { owner in
            NotificationGroupsService(client: try SupabaseClientProvider.shared.client(), accountID: owner)
        },
        reconcile: @escaping @MainActor (UUID, NotificationGroupsPreferences) async -> Void = { owner, preferences in
            guard let client = try? SupabaseClientProvider.shared.client(), client.auth.currentUser?.id == owner else { return }
            NearbyCafeReminderCoordinator.shared.activate(accountID: owner)
            NearbyCafeReminderCoordinator.shared.setReminderGroupEnabled(preferences.remindersEnabled)
            await NotificationDeviceCoordinator.shared.applyPushPreference(enabled: preferences.anyPushEnabled, accountID: owner)
            guard client.auth.currentUser?.id == owner else { return }
            await MugsyReminderCoordinator.shared.activate(accountID: owner)
            guard client.auth.currentUser?.id == owner else { return }
            await NotificationDeviceCoordinator.shared.refreshReflectionDeliveryCapability()
        },
        requestPermission: @escaping @MainActor (UUID) async -> Void = { owner in
            guard let client = try? SupabaseClientProvider.shared.client(), client.auth.currentUser?.id == owner else { return }
            let device = NotificationDeviceCoordinator.shared
            await device.refreshPermission()
            guard client.auth.currentUser?.id == owner, device.permissionState == .notRequested else { return }
            _ = await device.requestAuthorization(source: .notificationSettings)
        },
        timezoneName: @escaping @MainActor () -> String = { TimeZone.current.identifier }
    ) {
        self.makeService = makeService
        self.reconcile = reconcile
        self.requestPermission = requestPermission
        self.timezoneName = timezoneName
    }

    func load(accountID owner: UUID?) async {
        guard !Task.isCancelled else { return }
        // A foreground refresh must not interleave a same-account snapshot
        // with an explicit switch save. Identity changes still invalidate it.
        if accountID == owner, isSaving { return }
        if accountID != owner {
            generation = UUID()
            service = nil
            pending = nil
            preferences = .init()
            backendAvailable = false
            isSaving = false
            saveID = nil
            errorMessage = nil
        }
        accountID = owner
        guard let owner else { isLoading = false; return }
        let expected = generation
        let operation = UUID(); loadID = operation
        isLoading = true
        defer { if generation == expected, loadID == operation { isLoading = false } }
        do {
            let candidate = try makeService(owner)
            let loaded = try await candidate.fetch()
            guard isCurrent(owner, expected), loadID == operation else { return }
            service = candidate
            adopt(loaded)
            backendAvailable = true
            errorMessage = nil
            if let pending, loaded.isEnabled(pending.group) == pending.enabled { self.pending = nil }
            await reconcile(owner, preferences)
        } catch {
            guard isCurrent(owner, expected), loadID == operation else { return }
            backendAvailable = false
            errorMessage = "Couldn’t load your notification choices. Try again when connected."
        }
    }

    @discardableResult
    func set(group: NotificationGroup, enabled: Bool) async -> Bool {
        guard let owner = accountID, let service, backendAvailable, !isSaving, !isLoading else { return false }
        if preferences.isEnabled(group) == enabled, pending == nil { return true }
        let expected = generation
        let operation = UUID(); saveID = operation
        let previousEnabled = preferences.isEnabled(group)
        let mutation: Mutation
        if let pending, pending.group == group, pending.enabled == enabled {
            mutation = pending
        } else {
            mutation = Mutation(group: group, enabled: enabled, expectedRevision: preferences.revision,
                requestID: UUID(), timezoneName: timezoneName())
        }
        pending = mutation
        isSaving = true
        errorMessage = nil
        defer {
            if isCurrent(owner, expected), saveID == operation { isSaving = false; saveID = nil }
        }
        do {
            let saved = try await service.set(group: mutation.group, enabled: mutation.enabled,
                expectedRevision: mutation.expectedRevision, requestID: mutation.requestID, timezoneName: mutation.timezoneName)
            guard isCurrent(owner, expected), saveID == operation else { return false }
            guard saved.revision >= preferences.revision else {
                pending = nil
                errorMessage = "Your notification choices changed. Please try again."
                return false
            }
            adopt(saved)
            pending = nil
            backendAvailable = true
            await reconcile(owner, preferences)
            guard isCurrent(owner, expected), saveID == operation else { return false }
            if enabled && !previousEnabled && preferences.isEnabled(group) { await requestPermission(owner) }
            return isCurrent(owner, expected)
        } catch {
            guard isCurrent(owner, expected), saveID == operation else { return false }
            let conflict = Self.isConflict(error)
            if conflict { pending = nil }
            // Re-read before presenting an error: a response may have been
            // lost after commit. Never claim a rollback that the server did
            // not confirm. Unknown attempts retain their idempotency key.
            do {
                let loaded = try await service.fetch()
                guard isCurrent(owner, expected), saveID == operation else { return false }
                adopt(loaded)
                backendAvailable = true
                await reconcile(owner, preferences)
                guard isCurrent(owner, expected), saveID == operation else { return false }
                if !conflict, loaded.isEnabled(group) == enabled {
                    pending = nil
                    errorMessage = nil
                    if enabled && !previousEnabled && preferences.isEnabled(group) { await requestPermission(owner) }
                    return isCurrent(owner, expected)
                }
            } catch {
                guard isCurrent(owner, expected), saveID == operation else { return false }
                backendAvailable = false
            }
            errorMessage = conflict
                ? "Your notification choices changed. Please try again."
                : "Couldn’t confirm that change. Your last confirmed choices are shown."
            return false
        }
    }

    @discardableResult
    func retry() async -> Bool {
        guard let owner = accountID, !isSaving, !isLoading else { return false }
        let expected = generation
        guard let intent = pending else {
            await load(accountID: owner)
            return isCurrent(owner, expected) && backendAvailable
        }
        let previouslyEnabled = preferences.isEnabled(intent.group)
        if !backendAvailable { await load(accountID: owner) }
        guard isCurrent(owner, expected), backendAvailable else { return false }
        // A fresh authenticated read may already have established that the
        // earlier unknown request committed. Do not issue a new broad choice.
        if pending == nil, preferences.isEnabled(intent.group) == intent.enabled {
            if intent.enabled && !previouslyEnabled { await requestPermission(owner) }
            return isCurrent(owner, expected)
        }
        return await set(group: intent.group, enabled: intent.enabled)
    }

    /// An existing account may already have an enabled group before this
    /// installation has asked iOS. This explicit action changes no app consent.
    func requestSystemPermission() async {
        guard let owner = accountID, backendAvailable, !isLoading, !isSaving,
              preferences.anyPushEnabled else { return }
        await requestPermission(owner)
    }

    private func isCurrent(_ owner: UUID, _ expected: UUID) -> Bool {
        accountID == owner && generation == expected
    }

    private func adopt(_ value: NotificationGroupsPreferences) {
        if value.revision >= preferences.revision { preferences = value }
    }

    private static func isConflict(_ error: Error) -> Bool {
        if let value = error as? NotificationGroupsConflict { return value.isConflict }
        let description = String(describing: error)
        return description.contains("40001") || description.localizedCaseInsensitiveContains("choices changed")
            || description.localizedCaseInsensitiveContains("preferences changed")
    }
}

/// Injected contracts may report a stale revision without importing the
/// networking package into coordinator race tests.
protocol NotificationGroupsConflict: Error { var isConflict: Bool { get } }
