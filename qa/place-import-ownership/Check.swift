import Foundation

/// Compiles the unmodified production coordinator with local dependency doubles.
/// The suspended transport reproduces a late response after account switching.
@main
struct PlaceImportOwnershipCheck {
    @MainActor
    static func main() async {
        let ownerA = UUID(), ownerB = UUID()
        let manager = DataManager()
        manager.switchAccount(ownerA)
        let command = PendingPlaceImport(commandID: UUID(), name: "Owner A Cafe", accountContext: ownerA)
        await PendingPlaceImportQueue.shared.append(command)
        let coordinator = PendingPlaceImportCoordinator()
        let drain = Task { await coordinator.drain(dataManager: manager, accountID: ownerA) }
        for _ in 0..<1000 {
            if FixtureTransport.shared.continuation != nil { break }
            await Task.yield()
        }
        guard let complete = FixtureTransport.shared.continuation else {
            print("SETUP FAILED: transport never suspended")
            exit(2)
        }
        manager.switchAccount(ownerB)
        complete.resume(returning: RemoteCafeStateSummary(cafe: command.cafe))
        await drain.value
        guard manager.appData.cafes.isEmpty else {
            print("FAIL: late account-A response inserted \(manager.appData.cafes.map(\.name)) into account B")
            exit(1)
        }
        guard (await PendingPlaceImportQueue.shared.imports()).contains(where: { $0.id == command.id }) else {
            print("FAIL: stale account-A drain acknowledged the durable import")
            exit(1)
        }
        print("PASS: late account-A response cannot mutate account B or acknowledge its import")
    }
}
