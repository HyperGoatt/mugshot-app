import Foundation
import Testing
@testable import testMugshot

/// Production coordinator tests with deterministic network suspension points.
/// Every permission and device-reconciliation effect is injected and recorded.
@MainActor
@Suite(.serialized)
struct NotificationGroupsCoordinatorTests {
    @Test func loadingExistingChoicesNeverWritesOrRequestsPermission() async {
        let owner = UUID(), service = NotificationGroupsTestService()
        service.preferences = .init(remindersEnabled: true, friendActivityEnabled: false,
            anyPushEnabled: true, revision: 4, deliveryMode: "shadow")
        let fixture = makeHarness(service: service)
        await fixture.coordinator.load(accountID: owner)
        #expect(fixture.coordinator.preferences == service.preferences)
        #expect(fixture.coordinator.backendAvailable)
        #expect(service.mutations.isEmpty)
        #expect(fixture.effects.permissions.isEmpty)
        #expect(fixture.effects.reconciliations.count == 1)
        #expect(fixture.effects.reconciliations.first?.0 == owner)
    }

    @Test func explicitSystemPermissionRequiresAnEnabledGroupAndNeverChangesConsent() async {
        let owner = UUID(), service = NotificationGroupsTestService()
        let fixture = makeHarness(service: service)
        await fixture.coordinator.load(accountID: owner)
        await fixture.coordinator.requestSystemPermission()
        #expect(fixture.effects.permissions.isEmpty)
        service.preferences = .init(friendActivityEnabled: true, anyPushEnabled: true, revision: 1)
        await fixture.coordinator.load(accountID: owner)
        #expect(fixture.effects.permissions.isEmpty)
        await fixture.coordinator.requestSystemPermission()
        #expect(fixture.effects.permissions == [owner])
        #expect(service.mutations.isEmpty)
        #expect(!fixture.coordinator.preferences.remindersEnabled)
    }

    @Test func disablingFriendActivityPreservesRemindersAndRemotePush() async {
        let owner = UUID(), service = NotificationGroupsTestService()
        service.preferences = .init(remindersEnabled: true, friendActivityEnabled: true,
            anyPushEnabled: true, revision: 2, deliveryMode: "shadow")
        let fixture = makeHarness(service: service)
        await fixture.coordinator.load(accountID: owner)
        #expect(await fixture.coordinator.set(group: .friendActivity, enabled: false))
        #expect(fixture.coordinator.preferences.remindersEnabled)
        #expect(!fixture.coordinator.preferences.friendActivityEnabled)
        #expect(fixture.coordinator.preferences.anyPushEnabled)
        #expect(service.mutations.count == 1)
        #expect(service.mutations.first?.group == .friendActivity)
        #expect(service.mutations.first?.expectedRevision == 2)
        #expect(fixture.effects.reconciliations.last?.1.anyPushEnabled == true)
        #expect(fixture.effects.permissions.isEmpty)
    }

    @Test func pendingWriteKeepsConfirmedSwitchStateUntilItsResponse() async throws {
        let owner = UUID(), service = NotificationGroupsTestService()
        var finish: ((NotificationGroupsPreferences) -> Void)?
        service.setHandler = { _ in
            await withCheckedContinuation { continuation in
                finish = { continuation.resume(returning: $0) }
            }
        }
        let fixture = makeHarness(service: service)
        await fixture.coordinator.load(accountID: owner)
        let update = Task { await fixture.coordinator.set(group: .reminders, enabled: true) }
        #expect(await waitFor { finish != nil })
        #expect(fixture.coordinator.isSaving)
        #expect(!fixture.coordinator.preferences.remindersEnabled)
        #expect(!fixture.coordinator.preferences.anyPushEnabled)
        #expect(fixture.effects.permissions.isEmpty)
        let complete = try #require(finish)
        complete(.init(remindersEnabled: true, anyPushEnabled: true, revision: 1))
        #expect(await update.value)
        #expect(!fixture.coordinator.isSaving)
        #expect(fixture.coordinator.preferences.remindersEnabled)
        #expect(fixture.effects.permissions == [owner])
    }

    @Test func lateFetchForPreviousAccountCannotReplaceCurrentChoices() async throws {
        let oldOwner = UUID(), owner = UUID()
        let oldService = NotificationGroupsTestService(), service = NotificationGroupsTestService()
        service.preferences = .init(friendActivityEnabled: true, anyPushEnabled: true, revision: 3)
        var finishOld: ((NotificationGroupsPreferences) -> Void)?
        oldService.fetchHandler = {
            await withCheckedContinuation { continuation in
                finishOld = { continuation.resume(returning: $0) }
            }
        }
        let fixture = makeHarness(factory: { $0 == oldOwner ? oldService : service })
        let oldLoad = Task { await fixture.coordinator.load(accountID: oldOwner) }
        #expect(await waitFor { finishOld != nil })
        await fixture.coordinator.load(accountID: owner)
        let completeOld = try #require(finishOld)
        completeOld(.init(remindersEnabled: true, anyPushEnabled: true, revision: 99))
        await oldLoad.value
        #expect(fixture.coordinator.accountID == owner)
        #expect(fixture.coordinator.preferences == service.preferences)
        #expect(!fixture.coordinator.isLoading)
        #expect(fixture.effects.reconciliations.map { $0.0 } == [owner])
        #expect(fixture.effects.permissions.isEmpty)
    }

    @Test func accountSwitchClearsPendingSaveAndRejectsItsLateCallback() async throws {
        let oldOwner = UUID(), owner = UUID()
        let oldService = NotificationGroupsTestService(), service = NotificationGroupsTestService()
        var finishOld: ((NotificationGroupsPreferences) -> Void)?
        oldService.setHandler = { _ in
            await withCheckedContinuation { continuation in
                finishOld = { continuation.resume(returning: $0) }
            }
        }
        let fixture = makeHarness(factory: { $0 == oldOwner ? oldService : service })
        await fixture.coordinator.load(accountID: oldOwner)
        let oldSave = Task { await fixture.coordinator.set(group: .reminders, enabled: true) }
        #expect(await waitFor { finishOld != nil })
        #expect(fixture.coordinator.isSaving)
        await fixture.coordinator.load(accountID: owner)
        #expect(!fixture.coordinator.isSaving)
        let completeOld = try #require(finishOld)
        completeOld(.init(remindersEnabled: true, anyPushEnabled: true, revision: 99))
        #expect(await oldSave.value == false)
        #expect(fixture.coordinator.accountID == owner)
        #expect(fixture.coordinator.preferences == service.preferences)
        #expect(fixture.effects.permissions.isEmpty)
        #expect(await fixture.coordinator.set(group: .friendActivity, enabled: true))
        #expect(fixture.effects.permissions == [owner])
        #expect(!fixture.coordinator.preferences.remindersEnabled)
    }

    @Test func overlappingLoadsAdoptOnlyTheLatestOperation() async throws {
        let owner = UUID()
        let oldService = NotificationGroupsTestService(), service = NotificationGroupsTestService()
        service.preferences = .init(friendActivityEnabled: true, anyPushEnabled: true, revision: 2)
        var finishOld: ((NotificationGroupsPreferences) -> Void)?
        oldService.fetchHandler = {
            await withCheckedContinuation { continuation in
                finishOld = { continuation.resume(returning: $0) }
            }
        }
        var serviceCount = 0
        let fixture = makeHarness(factory: { _ in
            serviceCount += 1
            return serviceCount == 1 ? oldService : service
        })
        let oldLoad = Task { await fixture.coordinator.load(accountID: owner) }
        #expect(await waitFor { finishOld != nil })
        await fixture.coordinator.load(accountID: owner)
        let completeOld = try #require(finishOld)
        completeOld(.init(remindersEnabled: true, anyPushEnabled: true, revision: 99))
        await oldLoad.value
        #expect(fixture.coordinator.preferences == service.preferences)
        #expect(!fixture.coordinator.isLoading)
        #expect(fixture.effects.reconciliations.count == 1)
    }

    @Test func sameAccountForegroundReloadDoesNotInterleaveWithPendingSave() async throws {
        let owner = UUID(), service = NotificationGroupsTestService()
        var finishSave: ((NotificationGroupsPreferences) -> Void)?
        service.setHandler = { _ in
            await withCheckedContinuation { continuation in
                finishSave = { continuation.resume(returning: $0) }
            }
        }
        let fixture = makeHarness(service: service)
        await fixture.coordinator.load(accountID: owner)
        let save = Task { await fixture.coordinator.set(group: .reminders, enabled: true) }
        #expect(await waitFor { finishSave != nil })
        await fixture.coordinator.load(accountID: owner)
        #expect(service.fetchCount == 1)
        #expect(fixture.coordinator.isSaving)
        #expect(!fixture.coordinator.isLoading)
        #expect(!fixture.coordinator.preferences.remindersEnabled)
        let completeSave = try #require(finishSave)
        completeSave(.init(remindersEnabled: true, anyPushEnabled: true, revision: 1))
        #expect(await save.value)
        #expect(fixture.coordinator.preferences.revision == 1)
        #expect(fixture.coordinator.preferences.remindersEnabled)
        #expect(!fixture.coordinator.isSaving)
        #expect(fixture.coordinator.errorMessage == nil)
        #expect(fixture.effects.permissions == [owner])
    }

    @Test func unknownWriteRetainsIdempotencyKeyAndOriginalTimezoneForRetry() async {
        let owner = UUID(), service = NotificationGroupsTestService()
        var zone = "America/New_York"
        service.setHandler = { [weak service] mutation in
            guard let service else { throw URLError(.cancelled) }
            if service.mutations.count == 1 { throw URLError(.networkConnectionLost) }
            return try service.apply(mutation)
        }
        let fixture = makeHarness(service: service, timezone: { zone })
        await fixture.coordinator.load(accountID: owner)
        #expect(await fixture.coordinator.set(group: .reminders, enabled: true) == false)
        #expect(!fixture.coordinator.preferences.remindersEnabled)
        #expect(fixture.coordinator.backendAvailable)
        #expect(fixture.coordinator.errorMessage != nil)
        #expect(fixture.effects.permissions.isEmpty)
        zone = "Europe/London"
        #expect(await fixture.coordinator.retry())
        #expect(service.mutations.count == 2)
        #expect(service.mutations.first == service.mutations.last)
        #expect(service.mutations.last?.timezoneName == "America/New_York")
        #expect(fixture.coordinator.preferences.remindersEnabled)
        #expect(fixture.effects.permissions == [owner])
    }

    @Test func lostResponseAfterCommitUsesReadbackWithoutAnotherWrite() async {
        let owner = UUID(), service = NotificationGroupsTestService()
        service.setHandler = { [weak service] mutation in
            guard let service else { throw URLError(.cancelled) }
            _ = try service.apply(mutation)
            throw URLError(.networkConnectionLost)
        }
        let fixture = makeHarness(service: service)
        await fixture.coordinator.load(accountID: owner)
        #expect(await fixture.coordinator.set(group: .friendActivity, enabled: true))
        #expect(service.mutations.count == 1)
        #expect(service.fetchCount == 2)
        #expect(fixture.coordinator.preferences.friendActivityEnabled)
        #expect(!fixture.coordinator.preferences.remindersEnabled)
        #expect(fixture.coordinator.errorMessage == nil)
        #expect(fixture.effects.permissions == [owner])
    }

    @Test func revisionConflictReloadsAndRequiresANewExplicitWrite() async {
        let owner = UUID(), service = NotificationGroupsTestService()
        service.setHandler = { [weak service] _ in
            service?.preferences = .init(friendActivityEnabled: true, anyPushEnabled: true, revision: 3)
            throw NotificationGroupsTestConflict()
        }
        let fixture = makeHarness(service: service)
        await fixture.coordinator.load(accountID: owner)
        #expect(await fixture.coordinator.set(group: .reminders, enabled: true) == false)
        #expect(service.mutations.count == 1)
        #expect(service.fetchCount == 2)
        #expect(fixture.coordinator.preferences.revision == 3)
        #expect(fixture.coordinator.preferences.friendActivityEnabled)
        #expect(!fixture.coordinator.preferences.remindersEnabled)
        #expect(fixture.effects.permissions.isEmpty)
        #expect(fixture.coordinator.errorMessage != nil)
        service.setHandler = nil
        #expect(await fixture.coordinator.set(group: .reminders, enabled: true))
        #expect(service.mutations.count == 2)
        #expect(service.mutations[1].expectedRevision == 3)
        #expect(service.mutations[0].requestID != service.mutations[1].requestID)
        #expect(fixture.coordinator.preferences.remindersEnabled)
        #expect(fixture.coordinator.preferences.friendActivityEnabled)
    }

    @Test func onlyAnExplicitOffToOnTransitionRequestsPermission() async {
        let owner = UUID(), service = NotificationGroupsTestService()
        let fixture = makeHarness(service: service)
        await fixture.coordinator.load(accountID: owner)
        #expect(fixture.effects.permissions.isEmpty)
        #expect(await fixture.coordinator.set(group: .reminders, enabled: false))
        #expect(service.mutations.isEmpty)
        #expect(await fixture.coordinator.set(group: .reminders, enabled: true))
        #expect(fixture.effects.permissions == [owner])
        #expect(await fixture.coordinator.set(group: .reminders, enabled: true))
        #expect(service.mutations.count == 1)
        #expect(fixture.effects.permissions == [owner])
        #expect(await fixture.coordinator.set(group: .friendActivity, enabled: true))
        #expect(fixture.effects.permissions == [owner, owner])
        #expect(await fixture.coordinator.set(group: .friendActivity, enabled: false))
        #expect(await fixture.coordinator.set(group: .reminders, enabled: false))
        #expect(fixture.effects.permissions == [owner, owner])
        #expect(!fixture.coordinator.preferences.anyPushEnabled)
    }

    private func makeHarness(service: NotificationGroupsTestService,
                             timezone: @escaping @MainActor () -> String = { "America/New_York" }) -> NotificationGroupsTestHarness {
        makeHarness(factory: { _ in service }, timezone: timezone)
    }

    private func makeHarness(factory: @escaping @MainActor (UUID) throws -> any NotificationGroupsServicing,
                             timezone: @escaping @MainActor () -> String = { "America/New_York" }) -> NotificationGroupsTestHarness {
        let effects = NotificationGroupsTestEffects()
        let coordinator = NotificationGroupsCoordinator(makeService: factory,
            reconcile: { owner, preferences in effects.reconciliations.append((owner, preferences)) },
            requestPermission: { owner in effects.permissions.append(owner) }, timezoneName: timezone)
        return NotificationGroupsTestHarness(coordinator: coordinator, effects: effects)
    }

    private func waitFor(_ condition: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }
}

@MainActor
private struct NotificationGroupsTestHarness {
    let coordinator: NotificationGroupsCoordinator
    let effects: NotificationGroupsTestEffects
}

@MainActor
private final class NotificationGroupsTestEffects {
    var reconciliations: [(UUID, NotificationGroupsPreferences)] = []
    var permissions: [UUID] = []
}

private struct NotificationGroupsTestMutation: Equatable {
    let group: NotificationGroup
    let enabled: Bool
    let expectedRevision: Int
    let requestID: UUID
    let timezoneName: String
}

private struct NotificationGroupsTestConflict: NotificationGroupsConflict {
    let isConflict = true
}

@MainActor
private final class NotificationGroupsTestService: NotificationGroupsServicing {
    var preferences = NotificationGroupsPreferences()
    var fetchHandler: (() async throws -> NotificationGroupsPreferences)?
    var setHandler: ((NotificationGroupsTestMutation) async throws -> NotificationGroupsPreferences)?
    var fetchCount = 0
    var mutations: [NotificationGroupsTestMutation] = []

    func fetch() async throws -> NotificationGroupsPreferences {
        fetchCount += 1
        if let fetchHandler { return try await fetchHandler() }
        return preferences
    }

    func set(group: NotificationGroup, enabled: Bool, expectedRevision: Int,
             requestID: UUID, timezoneName: String) async throws -> NotificationGroupsPreferences {
        let mutation = NotificationGroupsTestMutation(group: group, enabled: enabled,
            expectedRevision: expectedRevision, requestID: requestID, timezoneName: timezoneName)
        mutations.append(mutation)
        if let setHandler { return try await setHandler(mutation) }
        return try apply(mutation)
    }

    func apply(_ mutation: NotificationGroupsTestMutation) throws -> NotificationGroupsPreferences {
        guard mutation.expectedRevision == preferences.revision else { throw NotificationGroupsTestConflict() }
        if mutation.group == .reminders { preferences.remindersEnabled = mutation.enabled }
        else { preferences.friendActivityEnabled = mutation.enabled }
        preferences.anyPushEnabled = preferences.remindersEnabled || preferences.friendActivityEnabled
        preferences.revision += 1
        return preferences
    }
}
