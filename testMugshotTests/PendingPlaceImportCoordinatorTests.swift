import Foundation
import Supabase
import Testing
@testable import testMugshot

/// Actual production coordinator, DataManager and durable queue; no live SDK
/// client, credentials, app-group defaults or production analytics are used.
@MainActor
@Suite(.serialized)
struct PendingPlaceImportCoordinatorTests {
    @Test func aStaleDrainCannotWriteBeforeAnyNetworkSuspension() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let ownerA = UUID(), ownerB = UUID()
        fixture.activate(ownerB)
        let command = fixture.command(owner: ownerA)
        await fixture.queue.append(command)

        await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA)

        #expect(fixture.manager.appData.cafes.isEmpty)
        #expect(fixture.backend.factoryOwners.isEmpty)
        #expect(await fixture.queue.imports() == [command])
    }

    @Test func lateAccountAResponseCannotMutateAccountBOrAcknowledgeItsImport() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let ownerA = UUID(), ownerB = UUID()
        fixture.activate(ownerA)
        let command = fixture.command(owner: ownerA)
        await fixture.queue.append(command)
        let gate = PlaceImportGate<RemoteCafeStateSummary>()
        fixture.backend.setHandler = { _, _, _ in await gate.wait() }
        let drain = Task { await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA) }
        #expect(await fixture.waitFor { gate.started })
        fixture.activate(ownerB)
        gate.finish(fixture.result(command, owner: ownerA))
        await drain.value

        #expect(fixture.manager.appData.currentUser?.id == ownerB)
        #expect(fixture.manager.appData.cafes.isEmpty)
        #expect(fixture.backend.interactions.isEmpty)
        #expect(fixture.coordinator.lastImportedCafeName == nil)
        #expect(fixture.coordinator.recovery == nil)
        #expect(await fixture.queue.imports() == [command])
    }

    @Test func anAccountRoundTripRejectsTheOriginalActivationResponse() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let ownerA = UUID(), ownerB = UUID()
        fixture.activate(ownerA)
        let command = fixture.command(owner: ownerA)
        await fixture.queue.append(command)
        let gate = PlaceImportGate<RemoteCafeStateSummary>()
        fixture.backend.setHandler = { _, _, _ in await gate.wait() }
        let drain = Task { await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA) }
        #expect(await fixture.waitFor { gate.started })
        fixture.activate(ownerB)
        fixture.activate(ownerA)
        let response = fixture.result(command, owner: ownerA)
        gate.finish(response)
        await drain.value

        #expect(fixture.manager.appData.cafes.allSatisfy { $0.remoteCafeId != response.cafe.id })
        #expect(fixture.backend.interactions.isEmpty)
        #expect(fixture.coordinator.lastImportedCafeName == nil)
        #expect(await fixture.queue.imports() == [command])
    }

    @Test func aNewOwnerDrainIsNotLostBehindTheOldNetworkCall() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let ownerA = UUID(), ownerB = UUID()
        fixture.activate(ownerA)
        let commandA = fixture.command(owner: ownerA, name: "A Private Cafe")
        let commandB = fixture.command(owner: ownerB, name: "B Private Cafe")
        await fixture.queue.append(commandA)
        await fixture.queue.append(commandB)
        let gate = PlaceImportGate<RemoteCafeStateSummary>()
        fixture.backend.setHandler = { owner, _, command in
            if owner == ownerA { return await gate.wait() }
            return fixture.result(command, owner: owner)
        }
        let drainA = Task { await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA) }
        #expect(await fixture.waitFor { gate.started })
        fixture.activate(ownerB)
        await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerB)
        gate.finish(fixture.result(commandA, owner: ownerA))
        await drainA.value

        #expect(fixture.backend.setOwners == [ownerA, ownerB])
        #expect(fixture.manager.appData.cafes.map(\.name) == [commandB.name])
        #expect(fixture.coordinator.lastImportedCafeName == commandB.name)
        #expect(await fixture.queue.imports() == [commandA])
    }

    @Test func aGuestCommandFreezesItsFirstAuthenticatedOwnerBeforeWaiting() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let ownerA = UUID(), ownerB = UUID()
        fixture.activate(ownerA)
        let command = fixture.command(owner: nil)
        await fixture.queue.append(command)
        let gate = PlaceImportGate<RemoteCafeStateSummary>()
        fixture.backend.setHandler = { _, _, _ in await gate.wait() }
        let drain = Task { await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA) }
        #expect(await fixture.waitFor { gate.started })
        let persistedBeforeReply = await PendingPlaceImportQueue(defaults: fixture.defaults).imports()
        #expect(persistedBeforeReply.first?.accountContext == ownerA)
        fixture.activate(ownerB)
        await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerB)
        gate.finish(fixture.result(command, owner: ownerA))
        await drain.value

        let reloaded = await PendingPlaceImportQueue(defaults: fixture.defaults).imports()
        #expect(reloaded.count == 1)
        #expect(reloaded.first?.id == command.id)
        #expect(reloaded.first?.accountContext == ownerA)
        #expect(reloaded.first?.note == command.note)
        #expect(fixture.backend.setOwners == [ownerA])
        #expect(fixture.manager.appData.cafes.isEmpty)
    }

    @Test func guestImportStillSavesLocallyWithoutCreatingARemoteClient() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        fixture.activate(nil)
        let command = fixture.command(owner: nil)
        await fixture.queue.append(command)

        await fixture.coordinator.drain(dataManager: fixture.manager, accountID: nil)

        #expect(fixture.backend.factoryOwners.isEmpty)
        #expect(fixture.manager.appData.cafes.first?.discoveryNote == command.note)
        #expect(await fixture.queue.imports().isEmpty)
        let reopened = DataManager(defaults: fixture.defaults)
        reopened.prepareGuestSession()
        #expect(reopened.appData.cafes.map(\.name) == [command.name])
    }

    @Test func switchingDuringClientCreationStopsTheFirstRemoteWrite() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let ownerA = UUID(), ownerB = UUID()
        fixture.activate(ownerA)
        let command = fixture.command(owner: ownerA)
        await fixture.queue.append(command)
        let gate = PlaceImportGate<Void>()
        fixture.backend.factoryHandler = { _ in await gate.wait() }
        let drain = Task { await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA) }
        #expect(await fixture.waitFor { gate.started })
        fixture.activate(ownerB)
        gate.finish(())
        await drain.value

        #expect(fixture.backend.setOwners.isEmpty)
        #expect(fixture.manager.appData.cafes.isEmpty)
        #expect(await fixture.queue.imports() == [command])
    }

    @Test func wrongTransportOrResponseOwnerCannotCommitAnImport() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let owner = UUID(), other = UUID()
        fixture.activate(owner)
        let command = fixture.command(owner: owner)
        await fixture.queue.append(command)
        fixture.backend.currentOwner = other
        await fixture.coordinator.drain(dataManager: fixture.manager, accountID: owner)
        #expect(fixture.backend.setOwners.isEmpty)
        #expect(await fixture.queue.imports() == [command])

        fixture.backend.currentOwner = owner
        fixture.backend.setHandler = { _, _, command in fixture.result(command, owner: other) }
        await fixture.coordinator.drain(dataManager: fixture.manager, accountID: owner)
        #expect(fixture.manager.appData.cafes.allSatisfy { $0.remoteCafeId == nil })
        #expect(fixture.backend.interactions.isEmpty)
        #expect(fixture.coordinator.lastImportedCafeName == nil)
        #expect(await fixture.queue.imports() == [command])
    }

    @Test func aLateDenialFromAChangedTransportCannotPresentDestinationRecovery() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let ownerA = UUID(), ownerB = UUID()
        fixture.activate(ownerA)
        let command = fixture.command(owner: ownerA, list: UUID())
        await fixture.queue.append(command)
        let gate = PlaceImportGate<Void>()
        fixture.backend.setHandler = { _, _, _ in
            await gate.wait()
            throw PostgrestError(code: "42501", message: "fixture denial")
        }
        let drain = Task { await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA) }
        #expect(await fixture.waitFor { gate.started })
        fixture.backend.currentOwner = ownerB
        gate.finish(())
        await drain.value

        #expect(fixture.coordinator.recovery == nil)
        #expect(await fixture.queue.imports() == [command])
    }

    @Test func aLostResponseRetainsTheSameDurableCommandForRetry() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let owner = UUID()
        fixture.activate(owner)
        let command = fixture.command(owner: owner)
        await fixture.queue.append(command)
        fixture.backend.setHandler = { _, _, _ in throw URLError(.networkConnectionLost) }
        await fixture.coordinator.drain(dataManager: fixture.manager, accountID: owner)
        #expect(await fixture.queue.imports() == [command])
        #expect(fixture.coordinator.recovery == nil)
        #expect(fixture.coordinator.lastImportedCafeName == nil)

        fixture.backend.setHandler = nil
        let reopened = PendingPlaceImportCoordinator(queue: PendingPlaceImportQueue(defaults: fixture.defaults),
            clientFactory: fixture.backend.makeClient)
        await reopened.drain(dataManager: fixture.manager, accountID: owner)
        #expect(await fixture.queue.imports().isEmpty)
        #expect(fixture.backend.interactions == [command.id])
        #expect(fixture.manager.appData.cafes.first?.discoveryNote == command.note)
        #expect(reopened.lastImportedCafeName == command.name)
    }

    @Test func staleRecoveryAndCrossAccountDestinationsAreRejected() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let ownerA = UUID(), ownerB = UUID()
        fixture.activate(ownerA)
        let command = fixture.command(owner: ownerA, list: UUID())
        await fixture.queue.append(command)
        let editable = ShareExtensionCafeListCacheEntry(id: UUID(), title: "A list", accountID: ownerA, canEdit: true)
        let foreign = ShareExtensionCafeListCacheEntry(id: UUID(), title: "B list", accountID: ownerB, canEdit: true)
        let readOnly = ShareExtensionCafeListCacheEntry(id: UUID(), title: "Read only", accountID: ownerA, canEdit: false)
        await fixture.queue.cacheEligibleLists([editable, foreign, readOnly])
        fixture.backend.addHandler = { _, _ in throw PostgrestError(code: "42501", message: "fixture denial") }
        await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA)
        let recovery = try #require(fixture.coordinator.recovery)
        #expect(recovery.eligibleLists == [editable])

        fixture.activate(ownerB)
        #expect(fixture.coordinator.recovery == nil)
        await fixture.coordinator.keepInWantToTry(recovery.command, dataManager: fixture.manager, accountID: ownerB)
        await fixture.coordinator.retry(recovery.command, in: foreign, dataManager: fixture.manager, accountID: ownerB)
        let retained = try #require(await fixture.queue.imports().first)
        #expect(retained.destinationListID == command.destinationListID)
        #expect(retained.accountContext == ownerA)
        #expect(fixture.manager.appData.cafes.isEmpty)

        fixture.activate(ownerA)
        await fixture.coordinator.retry(recovery.command, in: foreign, dataManager: fixture.manager, accountID: ownerA)
        #expect(await fixture.queue.imports().first?.destinationListID == command.destinationListID)
        await fixture.coordinator.keepInWantToTry(recovery.command, dataManager: fixture.manager, accountID: ownerA)
        #expect(await fixture.queue.imports().first?.destinationListID == command.destinationListID)
        await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA)
        let currentRecovery = try #require(fixture.coordinator.recovery)
        fixture.backend.addHandler = nil
        await fixture.coordinator.keepInWantToTry(currentRecovery.command, dataManager: fixture.manager, accountID: ownerA)
        #expect(await fixture.queue.imports().isEmpty)
        #expect(fixture.coordinator.lastImportedCafeName == command.name)
    }

    @Test func switchingDuringInteractionPreventsListMutationAndAcknowledgement() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let ownerA = UUID(), ownerB = UUID()
        fixture.activate(ownerA)
        let command = fixture.command(owner: ownerA, list: UUID())
        await fixture.queue.append(command)
        let gate = PlaceImportGate<Void>()
        fixture.backend.interactionHandler = { _, _ in await gate.wait() }
        let drain = Task { await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA) }
        #expect(await fixture.waitFor { gate.started })
        fixture.activate(ownerB)
        gate.finish(())
        await drain.value

        #expect(fixture.backend.addedLists.isEmpty)
        #expect(fixture.manager.appData.cafes.isEmpty)
        #expect(fixture.coordinator.lastImportedCafeName == nil)
        #expect(await fixture.queue.imports() == [command])
    }

    @Test func cancellationKeepsTheDurableImportAndTheNextOwnerRequest() async throws {
        let fixture = try PlaceImportFixture()
        defer { fixture.cleanUp() }
        let ownerA = UUID(), ownerB = UUID()
        fixture.activate(ownerA)
        let commandA = fixture.command(owner: ownerA, name: "Cancelled A")
        let commandB = fixture.command(owner: ownerB, name: "Next B")
        await fixture.queue.append(commandA)
        await fixture.queue.append(commandB)
        let gate = PlaceImportGate<RemoteCafeStateSummary>()
        fixture.backend.setHandler = { owner, _, command in
            if owner == ownerA { return await gate.wait() }
            return fixture.result(command, owner: owner)
        }
        let drainA = Task { await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerA) }
        #expect(await fixture.waitFor { gate.started })
        drainA.cancel()
        fixture.activate(ownerB)
        await fixture.coordinator.drain(dataManager: fixture.manager, accountID: ownerB)
        gate.finish(fixture.result(commandA, owner: ownerA))
        await drainA.value
        #expect(await fixture.waitFor { fixture.coordinator.lastImportedCafeName == commandB.name })

        #expect(fixture.manager.appData.cafes.map(\.name) == [commandB.name])
        #expect(await fixture.queue.imports() == [commandA])
    }
}

@MainActor
private final class PlaceImportFixture {
    let suite = "PlaceImportTests.\(UUID())"
    let defaults: UserDefaults
    let manager: DataManager
    let queue: PendingPlaceImportQueue
    let backend = PlaceImportBackend()
    let coordinator: PendingPlaceImportCoordinator

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
        manager = DataManager(defaults: defaults)
        queue = PendingPlaceImportQueue(defaults: defaults)
        coordinator = PendingPlaceImportCoordinator(queue: queue, clientFactory: backend.makeClient)
    }

    func activate(_ owner: UUID?) {
        backend.currentOwner = owner
        guard let owner else { manager.prepareGuestSession(); return }
        manager.applyAuthenticatedProfile(SupabaseUserProfile(
            id: owner, displayName: "Fixture", username: "fixture_\(owner.uuidString.prefix(8))",
            bio: nil, location: nil, favoriteDrink: nil, instagramHandle: nil,
            avatarURL: nil, bannerURL: nil, websiteURL: nil
        ))
    }

    func command(owner: UUID?, name: String = "Fixture Cafe", list: UUID? = nil) -> PendingPlaceImport {
        PendingPlaceImport(commandID: UUID(), appleMapsPlaceID: "fixture:\(UUID())", name: name,
            address: "Fixture only", latitude: 40, longitude: -74, phoneNumber: nil,
            websiteURL: nil, source: .text, wantToTry: true, destinationListID: list,
            destinationListTitle: list == nil ? nil : "Fixture list", note: "Private note for \(name)",
            accountContext: owner, retryState: .queued, createdAt: Date(timeIntervalSince1970: 1_795_000_000))
    }

    func result(_ command: PendingPlaceImport, owner: UUID) -> RemoteCafeStateSummary {
        PlaceImportBackend.result(command, owner: owner)
    }

    func waitFor(_ predicate: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while ContinuousClock.now < deadline {
            if predicate() { return true }
            try? await Task.sleep(for: .milliseconds(2))
        }
        return predicate()
    }

    func cleanUp() { defaults.removePersistentDomain(forName: suite) }
}

@MainActor
private final class PlaceImportBackend {
    var currentOwner: UUID?
    var factoryOwners: [UUID] = []
    var setOwners: [UUID] = []
    var interactions: [UUID] = []
    var addedLists: [UUID] = []
    var factoryHandler: ((UUID) async throws -> Void)?
    var setHandler: ((UUID, Cafe, PendingPlaceImport) async throws -> RemoteCafeStateSummary)?
    var interactionHandler: ((SupabaseCafeSummary, PendingPlaceImport) async throws -> Void)?
    var addHandler: ((UUID, UUID) async throws -> Void)?

    func makeClient(_ owner: UUID) async throws -> PendingPlaceImportClient {
        factoryOwners.append(owner)
        try await factoryHandler?(owner)
        return PendingPlaceImportClient(currentAccountID: { self.currentOwner }, setCafeState: { cafe, command in
            self.setOwners.append(owner)
            if let setHandler = self.setHandler { return try await setHandler(owner, cafe, command) }
            return Self.result(command, owner: owner)
        }, recordInteraction: { cafe, command in
            self.interactions.append(command.id)
            try await self.interactionHandler?(cafe, command)
        }, addToList: { cafeID, listID in
            self.addedLists.append(listID)
            try await self.addHandler?(cafeID, listID)
        })
    }

    static func result(_ command: PendingPlaceImport, owner: UUID) -> RemoteCafeStateSummary {
        let id = command.id
        return RemoteCafeStateSummary(
            state: SupabaseCafeStateRow(id: UUID(), userId: owner, cafeId: id,
                isFavorite: false, wantToTry: true, createdAt: nil, updatedAt: nil),
            cafe: SupabaseCafeSummary(id: id, name: command.name, address: command.address,
                city: nil, latitude: command.latitude, longitude: command.longitude,
                applePlaceId: nil, appleMapsPlaceID: command.appleMapsPlaceID, websiteURL: nil)
        )
    }
}

@MainActor
private final class PlaceImportGate<Value> {
    private var continuation: CheckedContinuation<Value, Never>?
    private var releasedValue: Value?
    var started: Bool { continuation != nil }
    func wait() async -> Value {
        if let releasedValue { return releasedValue }
        return await withCheckedContinuation { continuation = $0 }
    }
    func finish(_ value: Value) {
        releasedValue = value
        let pending = continuation
        continuation = nil
        pending?.resume(returning: value)
    }
}
