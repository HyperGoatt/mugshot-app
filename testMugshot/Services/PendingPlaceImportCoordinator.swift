import Combine
import Foundation
import Supabase

struct PendingPlaceImportRecovery: Identifiable, Equatable {
    let command: PendingPlaceImport
    let eligibleLists: [ShareExtensionCafeListCacheEntry]
    var id: UUID { command.commandID }
}

enum PendingPlaceImportFailureDisposition: Equatable {
    case retry
    case destinationRecovery
}

enum PendingPlaceImportFailurePolicy {
    static func disposition(
        for error: Error,
        hasDestination: Bool
    ) -> PendingPlaceImportFailureDisposition {
        guard hasDestination,
              let postgrestError = error as? PostgrestError,
              postgrestError.code == "42501" else {
            return .retry
        }
        return .destinationRecovery
    }
}

enum PendingPlaceImportScopeError: Error {
    case accountChanged
}

/// A single import uses one verified bearer, never the shared client's changing
/// authentication state. The coordinator separately fences the presented owner.
@MainActor
struct PendingPlaceImportClient {
    var currentAccountID: () -> UUID?
    var setCafeState: (Cafe, PendingPlaceImport) async throws -> RemoteCafeStateSummary
    var recordInteraction: (SupabaseCafeSummary, PendingPlaceImport) async throws -> Void
    var addToList: (UUID, UUID) async throws -> Void

    static func live(accountID: UUID) async throws -> Self {
        let shared = try SupabaseClientProvider.shared.client()
        guard shared.auth.currentUser?.id == accountID else {
            throw PendingPlaceImportScopeError.accountChanged
        }
        let session = try await shared.auth.session
        guard shared.auth.currentUser?.id == accountID,
              session.user.id == accountID, !session.isExpired else {
            throw PendingPlaceImportScopeError.accountChanged
        }
        let configuration = try SupabaseConfiguration.load()
        let token = session.accessToken
        let client = SupabaseClient(
            supabaseURL: configuration.url,
            supabaseKey: configuration.publishableKey,
            options: .init(
                auth: .init(autoRefreshToken: false, accessToken: { token }),
                global: .init(session: URLSession(configuration: SupabaseClientProvider.requestConfiguration()))
            )
        )
        return Self(
            currentAccountID: { shared.auth.currentUser?.id },
            setCafeState: { cafe, command in
                try await CafeStateService(client: client).setCafeState(
                    userId: accountID, cafe: cafe, isFavorite: cafe.isFavorite,
                    wantToTry: command.wantToTry, discoveryNote: command.note,
                    discoverySource: .shareImport, discoveredAt: command.createdAt
                )
            },
            recordInteraction: { cafe, command in
                _ = try await DiscoveryInteractionService(client: client).record(
                    id: command.id, cafeID: cafe.id, appleMapsPlaceID: cafe.appleMapsPlaceID,
                    source: .shareImport, kind: .shareImported, occurredAt: command.createdAt
                )
            },
            addToList: { cafeID, listID in
                // This bearer-bound client has no Auth namespace. Preserve the
                // existing add-item RPC without consulting mutable SDK identity.
                _ = try await client.rpc("add_cafe_list_item_v2", params: PlaceImportListItem(
                    pListID: listID, pCafeID: cafeID, pNote: nil
                )).execute()
            }
        )
    }
}

private struct PlaceImportListItem: Encodable {
    let pListID: UUID
    let pCafeID: UUID
    let pNote: String?
    enum CodingKeys: String, CodingKey {
        case pListID = "p_list_id"
        case pCafeID = "p_cafe_id"
        case pNote = "p_note"
    }
}

@MainActor
final class PendingPlaceImportCoordinator: ObservableObject {
    @Published private(set) var recovery: PendingPlaceImportRecovery?
    @Published private(set) var lastImportedCafeName: String?

    private let queue: PendingPlaceImportQueue
    private let clientFactory: (UUID) async throws -> PendingPlaceImportClient
    private weak var observedManager: DataManager?
    private var accountObservation: AnyCancellable?
    private var accountID: UUID?
    private var activationID = UUID()
    private var isDraining = false
    private var pendingDrain: DrainRequest?

    private struct DrainRequest {
        let dataManager: DataManager
        let accountID: UUID?
        let activationID: UUID
    }

    init(
        queue: PendingPlaceImportQueue = .shared,
        clientFactory: @escaping (UUID) async throws -> PendingPlaceImportClient = PendingPlaceImportClient.live
    ) {
        self.queue = queue
        self.clientFactory = clientFactory
    }

    func drain(dataManager: DataManager, accountID: UUID?) async {
        observe(dataManager)
        guard dataManager.appData.currentUser?.id == accountID else { return }
        pendingDrain = DrainRequest(dataManager: dataManager, accountID: accountID, activationID: activationID)
        guard !isDraining else { return }
        isDraining = true
        defer {
            isDraining = false
            if let pendingDrain, isCurrent(pendingDrain) {
                Task { await self.drain(dataManager: pendingDrain.dataManager, accountID: pendingDrain.accountID) }
            }
        }
        while let request = pendingDrain {
            guard !Task.isCancelled else { return }
            pendingDrain = nil
            await performDrain(request)
        }
    }

    private func observe(_ dataManager: DataManager) {
        guard observedManager !== dataManager else { return }
        accountObservation = nil
        observedManager = dataManager
        activationID = UUID()
        accountObservation = dataManager.$appData.map { $0.currentUser?.id }.removeDuplicates()
            .sink { [weak self] owner in
                guard let self, self.accountID != owner else { return }
                self.accountID = owner
                self.activationID = UUID()
                self.pendingDrain = nil
                self.recovery = nil
                self.lastImportedCafeName = nil
            }
    }

    private func isCurrent(_ request: DrainRequest) -> Bool {
        observedManager === request.dataManager && accountID == request.accountID
            && activationID == request.activationID
            && request.dataManager.appData.currentUser?.id == request.accountID
    }

    private func requireCurrent(_ request: DrainRequest, client: PendingPlaceImportClient? = nil) throws {
        guard !Task.isCancelled, isCurrent(request),
              client == nil || client?.currentAccountID() == request.accountID else {
            throw PendingPlaceImportScopeError.accountChanged
        }
    }

    private func performDrain(_ request: DrainRequest) async {
        let commands = await queue.imports()
        guard isCurrent(request), !Task.isCancelled else { return }
        for original in commands {
            guard isCurrent(request), !Task.isCancelled else { return }
            guard original.accountContext == nil || original.accountContext == request.accountID else { continue }
            let command = assigningOwner(to: original, accountID: request.accountID)
            if command != original {
                // A guest command may enter the current account once. Freeze
                // that first owner before a network wait so a later login
                // cannot adopt its private note or destination accidentally.
                await queue.update(command)
                guard isCurrent(request), !Task.isCancelled else { return }
            }
            do {
                try await process(command, request: request)
                try requireCurrent(request)
                await queue.remove(command.commandID)
                guard isCurrent(request), !Task.isCancelled else {
                    // Actor acknowledgement can itself suspend. Restore the
                    // owner-bound promise if its activation ended meanwhile.
                    await queue.update(command)
                    return
                }
                lastImportedCafeName = command.name
                if recovery?.id == command.commandID { recovery = nil }
            } catch {
                guard isCurrent(request), !Task.isCancelled else { return }
                if error is PendingPlaceImportScopeError { return }
                var retry = command
                if PendingPlaceImportFailurePolicy.disposition(
                    for: error,
                    hasDestination: command.destinationListID != nil
                ) == .destinationRecovery {
                    retry.retryState = .needsDestinationRecovery
                    await queue.update(retry)
                    let eligibleLists = await queue.eligibleLists(accountID: request.accountID)
                    guard isCurrent(request), !Task.isCancelled else { return }
                    recovery = PendingPlaceImportRecovery(
                        command: retry,
                        eligibleLists: eligibleLists
                    )
                } else {
                    // Transport and session failures stay queued. The app drains
                    // them again on its next active cycle without telling the
                    // person that a still-valid list has gone stale.
                    retry.retryState = .queued
                    await queue.update(retry)
                }
                break
            }
        }
    }

    func keepInWantToTry(
        _ command: PendingPlaceImport,
        dataManager: DataManager,
        accountID: UUID?
    ) async {
        observe(dataManager)
        guard dataManager.appData.currentUser?.id == accountID,
              command.accountContext == nil || command.accountContext == accountID,
              recovery?.command == command, !Task.isCancelled else { return }
        let request = DrainRequest(dataManager: dataManager, accountID: accountID, activationID: activationID)
        var recovered = command
        recovered.destinationListID = nil
        recovered.destinationListTitle = nil
        recovered.retryState = .queued
        await queue.update(recovered)
        guard isCurrent(request), !Task.isCancelled else { return }
        recovery = nil
        await drain(dataManager: dataManager, accountID: accountID)
    }

    func retry(
        _ command: PendingPlaceImport,
        in list: ShareExtensionCafeListCacheEntry,
        dataManager: DataManager,
        accountID: UUID?
    ) async {
        observe(dataManager)
        guard dataManager.appData.currentUser?.id == accountID,
              command.accountContext == nil || command.accountContext == accountID,
              recovery?.command == command, recovery?.eligibleLists.contains(list) == true,
              list.accountID == accountID, list.canEdit, !Task.isCancelled else { return }
        let request = DrainRequest(dataManager: dataManager, accountID: accountID, activationID: activationID)
        var recovered = command
        recovered.destinationListID = list.id
        recovered.destinationListTitle = list.title
        recovered.retryState = .queued
        await queue.update(recovered)
        guard isCurrent(request), !Task.isCancelled else { return }
        recovery = nil
        await drain(dataManager: dataManager, accountID: accountID)
    }

    func dismissRecovery() {
        recovery = nil
    }

    private func process(
        _ command: PendingPlaceImport,
        request: DrainRequest
    ) async throws {
        try requireCurrent(request)
        let dataManager = request.dataManager
        let candidate = DiscoveryPlaceCandidate(cafe: command.cafe)
        let localCafe = dataManager.saveDiscoveryCandidate(
            candidate,
            wantToTry: command.wantToTry,
            note: command.note,
            source: .shareImport
        )

        guard let accountID = request.accountID else { return }
        let client = try await clientFactory(accountID)
        try requireCurrent(request, client: client)
        let result: RemoteCafeStateSummary
        do {
            result = try await client.setCafeState(localCafe, command)
        } catch {
            try requireCurrent(request, client: client)
            throw error
        }
        try requireCurrent(request, client: client)
        guard result.state.userId == accountID else { throw PendingPlaceImportScopeError.accountChanged }
        let synced = dataManager.upsertRemoteCafe(
            result.cafe,
            isFavorite: result.state.isFavorite,
            wantToTry: result.state.wantToTry
        )
        dataManager.updateDiscoveryNote(command.note, for: synced.id)
        _ = try? await client.recordInteraction(result.cafe, command)
        try requireCurrent(request, client: client)

        if let listID = command.destinationListID {
            do {
                try await client.addToList(result.cafe.id, listID)
            } catch {
                try requireCurrent(request, client: client)
                throw error
            }
            try requireCurrent(request, client: client)
        }
    }

    private func assigningOwner(to command: PendingPlaceImport, accountID: UUID?) -> PendingPlaceImport {
        guard command.accountContext == nil, let accountID else { return command }
        return PendingPlaceImport(
            commandID: command.commandID, appleMapsPlaceID: command.appleMapsPlaceID,
            name: command.name, address: command.address, latitude: command.latitude, longitude: command.longitude,
            phoneNumber: command.phoneNumber, websiteURL: command.websiteURL, source: command.source,
            wantToTry: command.wantToTry, destinationListID: command.destinationListID,
            destinationListTitle: command.destinationListTitle, note: command.note, accountContext: accountID,
            retryState: command.retryState, createdAt: command.createdAt
        )
    }
}
