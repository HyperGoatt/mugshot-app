#if DEBUG && targetEnvironment(simulator)
import SwiftUI

/// Exercise the actual extension view and foreground delivery with an isolated
/// UI-test inbox. No platform, Maps or model requests in this host.
struct SocialSheetPreview: View {
    let recipe: Bool
    @State private var post: SocialShareHandoff?
    @State private var inbox: RecipeInbox?
    @State private var closed = false

    var body: some View {
        Group {
            if closed {
                SocialSaveNotice()
            } else if let post, let inbox {
                SocialQueuedShareView(handoff: post, inbox: inbox,
                    request: { throw RecipeImportError.unavailable },
                    search: { query in
                        guard query.placeWords == "copper finch coffee albany ny" else { return [] }
                        let flags = ProcessInfo.processInfo.arguments
                        if flags.contains("--ui-testing-sheet-no-address") { return [] }
                        let place = SocialMapPlace(id: "fixture-branch", name: "Copper Finch Coffee",
                            address: "102 Oak Lane, Albany, NY 12203", latitude: 42.6, longitude: -73.8,
                            coffeeCategory: true, locality: "Albany", district: "Pine Hills")
                        guard flags.contains("--ui-testing-sheet-branches") else { return [place] }
                        var other = place
                        other.id = "fixture-second"
                        other.address = "22 Park Road, Albany, NY 12203"
                        return [place, other]
                    }, close: {
                        closed = true
                        RecipeInboxCoordinator.shared.activate(.guest)
                    })
            } else { ProgressView() }
        }
        .task {
            guard post == nil, let store = RecipeInboxCoordinator.shared.socialInbox,
                  store.root.lastPathComponent.hasPrefix("RecipeInbox-"),
                  store.root.standardizedFileURL.path.hasPrefix(FileManager.default.temporaryDirectory.standardizedFileURL.path)
            else { return }
            do {
                try store.activate("guest")
                let address = recipe ? "https://www.instagram.com/reel/FIXTURE/" : "https://www.tiktok.com/@sample/video/90210"
                let serving = RecipeImport(source: SocialPostLink(address)!.url.absoluteString,
                    drink: RecipePart(name: "Maple oat latte", items: [
                        .init(name: "Espresso", amount: 2, unit: "shots"),
                        .init(name: "Maple syrup", amount: 15, unit: "ml"),
                        .init(name: "Oat milk", amount: 120, unit: "ml")
                    ], steps: ["Stir the maple syrup into the espresso.", "Steam the oat milk and pour it over the espresso."]),
                    warnings: ["Check the quantities before saving."])
                let reading = SocialReading(cafes: [
                    .init(name: "Copper Finch Coffee Shop", city: "Albany, New York", area: "",
                          tip: "Try the cardamom bun with a flat white.", refs: [1])
                ], recipes: [], partial: false)
                let suggested = try reading.findings(source: address, evidence: [
                    .init(kind: "frame", position: 2, text: "Copper Finch Coffee"),
                    .init(kind: "caption", position: 0, text: "A morning walk #AlbanyNY")
                ])
                var item = SocialTicket(owner: "guest", source: address,
                                        findings: recipe ? .init(recipes: [serving]) : SocialFindings().reconciling(suggested))
                let flags = ProcessInfo.processInfo.arguments
                if flags.contains("--ui-testing-sheet-legacy-pin") {
                    var older = SocialCafe(name: "Copper Finch Coffee", city: "Colonie", area: "Albany")
                    older.tag = .init(street: "102 Oak Ln", district: "", alternateName: nil)
                    var current = SocialCafe(name: older.name, city: "Albany, NY", tip: "Try the cardamom bun.")
                    current.resolve([SocialMapPlace(id: "fixture-branch", name: older.name,
                        address: "102 Oak Lane, Albany, NY 12203", latitude: 42.6, longitude: -73.8,
                        coffeeCategory: true, locality: "Albany", district: "Pine Hills")])
                    item.findings.cafes = [older, current]
                }
                item.confirm(.review)
                inbox = store
                let submitted = try store.submitSocial(item)
                if flags.contains("--ui-testing-sheet-repeat"), let link = SocialPostLink(address) {
                    post = try SocialShareHandoff.begin(link, host: nil, owner: "guest", inbox: store)
                } else {
                    post = SocialShareHandoff(submitted, originated: item.id)
                }
            } catch { assertionFailure("Could not create isolated import") }
        }
    }
}
#endif
