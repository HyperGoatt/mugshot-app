import Foundation

/// Compiles the unmodified production coordinator with local dependency doubles.
/// The suspended transport reproduces a late response after account switching.
@main
struct PlaceImportOwnershipCheck {
    @MainActor
    static func main() async {
        let ownerA = UUID(), ownerB = UUID()
        let suiteName = "PlaceImportStandalone.\(UUID())"
        guard let defaults = UserDefaults(suiteName: suiteName) else { exit(2) }
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let queue = PendingPlaceImportQueue(defaults: defaults)
        let manager = DataManager()
        manager.switchAccount(ownerA)
        let command = PendingPlaceImport(commandID: UUID(), appleMapsPlaceID: "fixture-a",
            name: "Owner A Cafe", address: nil, latitude: 0, longitude: 0,
            phoneNumber: nil, websiteURL: nil, source: .text, wantToTry: true,
            destinationListID: nil, destinationListTitle: nil, note: "Private owner-A note",
            accountContext: ownerA, retryState: .queued, createdAt: Date())
        await queue.append(command)
        let transport = FixtureTransport()
        let coordinator = PendingPlaceImportCoordinator(queue: queue, clientFactory: { _ in
            PendingPlaceImportClient(currentAccountID: { manager.appData.currentUser?.id },
                setCafeState: { _, _ in await transport.set() },
                recordInteraction: { _, _ in }, addToList: { _, _ in })
        })
        let drain = Task { await coordinator.drain(dataManager: manager, accountID: ownerA) }
        for _ in 0..<1000 {
            if transport.continuation != nil { break }
            await Task.yield()
        }
        guard let complete = transport.continuation else {
            print("SETUP FAILED: transport never suspended")
            exit(2)
        }
        manager.switchAccount(ownerB)
        let remoteID = UUID()
        complete.resume(returning: RemoteCafeStateSummary(
            state: SupabaseCafeStateRow(id: UUID(), userId: ownerA, cafeId: remoteID,
                isFavorite: false, wantToTry: true, createdAt: nil, updatedAt: nil),
            cafe: SupabaseCafeSummary(id: remoteID, name: command.name, address: nil, city: nil,
                latitude: 0, longitude: 0, applePlaceId: nil, appleMapsPlaceID: "fixture-a", websiteURL: nil)))
        await drain.value
        guard manager.appData.cafes.isEmpty else {
            print("FAIL: late account-A response inserted \(manager.appData.cafes.map(\.name)) into account B")
            exit(1)
        }
        guard (await queue.imports()).contains(where: { $0.id == command.id }) else {
            print("FAIL: stale account-A drain acknowledged the durable import")
            exit(1)
        }
        print("PASS: late account-A response cannot mutate account B or acknowledge its import")
    }
}
