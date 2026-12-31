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
                    search: { _ in
                        [.init(id: "fixture-branch", name: "Copper Finch", address: "102 Oak Lane, Albany, NY 12203",
                               latitude: 42.6, longitude: -73.8, coffeeCategory: true, locality: "Albany", district: "Pine Hills")]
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
                var venue = SocialCafe(name: "Copper Finch Coffee", city: "Albany, NY", area: "Pine Hills", tip: "Try the cardamom bun with a flat white.")
                venue.requiresLocationConfirmation = true
                var item = SocialTicket(owner: "guest", source: address,
                                        findings: recipe ? .init(recipes: [serving]) : .init(cafes: [venue]))
                item.confirm(.review)
                inbox = store
                post = try SocialShareHandoff(store.submitSocial(item), originated: item.id)
            } catch { assertionFailure("Could not create isolated import") }
        }
    }
}
#endif
