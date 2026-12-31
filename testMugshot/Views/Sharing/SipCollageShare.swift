import LinkPresentation
import SwiftUI
import UIKit

extension View {
    func sipCollageShare(
        isPresented: Binding<Bool>,
        summary: LogASipV3PassportSummary,
        receiptVisibility: VisitVisibility?,
        context: JournalEntryContext
    ) -> some View {
        modifier(SipCollageShareModifier(
            requested: isPresented, summary: summary, receiptVisibility: receiptVisibility, context: context
        ))
    }
}

private struct CollageExport: Identifiable {
    let id = UUID()
    let title: String
    let image: UIImage
    let format: SipCollageFormat
}

private enum CollageNextStep {
    case edit
    case share
    case open(MugshotShareDestination, CollageExport)
}

private struct SipCollageShareModifier: ViewModifier {
    @Binding var requested: Bool
    let summary: LogASipV3PassportSummary
    let receiptVisibility: VisitVisibility?
    let context: JournalEntryContext

    @EnvironmentObject private var auth: AppAuthModel
    @EnvironmentObject private var data: DataManager
    @State private var draft: SipCollageDraft?
    @State private var export: CollageExport?
    @State private var activeExportID: UUID?
    @State private var sheetDismissed = false
    @State private var next: CollageNextStep?
    @State private var editing = false
    @State private var warning = false
    @State private var error: String?
    @State private var requestID: UUID?
    @State private var owner: UUID?
    @State private var handedOff = false

    private var account: UUID? { auth.authenticatedUser?.id ?? data.appData.currentUser?.id }

    func body(content: Content) -> some View {
        content
            .overlay {
                if requestID != nil {
                    ProgressView("Preparing image…")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                }
            }
            .onChange(of: requested, initial: true) { _, value in
                guard value else { return }
                requested = false
                guard requestID == nil, export == nil, !editing, !handedOff else { return }
                owner = account
                guard summary.isOwner else { return }
                if draft == nil {
                    draft = SipCollageDraft(source: SipCollageSource(
                        id: summary.visitID, visibility: receiptVisibility ?? summary.visibility,
                        context: context, drink: summary.drinkName, place: summary.contextName,
                        sip: summary.sipScore, cafe: summary.externalCafeRating,
                        photos: summary.photoImages, cover: summary.coverImage
                    ))
                }
                if SipCollageDraft.requiresWarning(requested: summary.visibility, saved: receiptVisibility,
                                                   additional: draft?.additional ?? []) {
                    warning = true
                } else {
                    requestID = UUID()
                }
            }
            .onChange(of: summary.visitID) { reset() }
            .onChange(of: account) { reset() }
            .onChange(of: auth.authenticatedUser?.id) { reset() }
            .onReceive(NotificationCenter.default.publisher(for: .mugshotSafetyAccessChanged)) { _ in
                reset()
            }
            .alert("Share beyond your Mugshot audience?", isPresented: $warning) {
                Button("Cancel", role: .cancel) {}
                Button("Continue") { requestID = UUID() }
            } message: {
                Text(privacyMessage)
            }
            .alert("Couldn’t share the image", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("Back to sharing") { requestID = UUID() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
            .task(id: requestID) {
                guard let id = requestID, let draft, owner == account else { return }
                let image = await Task.detached(priority: .userInitiated) { draft.artwork() }.value
                guard !Task.isCancelled, id == requestID, owner == account else { return }
                requestID = nil
                let prepared = CollageExport(title: draft.title, image: image, format: draft.output)
                activeExportID = prepared.id
                sheetDismissed = false
                export = prepared
                track(.handoffOpened)
            }
            .sheet(item: $export, onDismiss: {
                sheetDismissed = true
                resume()
            }) { prepared in
                CollageActivitySheet(export: prepared) { choice in
                    // UIKit can dismiss the controller before calling UIActivity.perform.
                    // The session outlives the sheet binding so either order works.
                    guard activeExportID == prepared.id, owner == account else { return }
                    activeExportID = nil
                    next = choice
                    if sheetDismissed { resume() } else { export = nil }
                } onComplete: { completed in
                    guard activeExportID == prepared.id, owner == account else { return }
                    activeExportID = nil
                    if completed { track(.systemShareCompleted) }
                    export = nil
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $editing, onDismiss: resume) {
                if let draft {
                    SipCollageEditor(initial: draft) { result in
                        if let result { self.draft = result }
                        next = .share
                        editing = false
                    }
                }
            }
    }

    private var privacyMessage: String {
        let prefix: String
        if let receiptVisibility, receiptVisibility == summary.visibility {
            prefix = receiptVisibility == .everyone
                ? "Your collage includes a restricted sip."
                : "Your sip stays \(receiptVisibility.rawValue) on Mugshot."
        } else {
            prefix = "The saved audience may differ from your selection."
        }
        return prefix + " Anyone who receives this image can keep it or share it outside Mugshot. Journal notes stay out."
    }

    private var safeContent: MugshotShareContent {
        MugshotShareContent(
            visitID: summary.visitID, isOwner: true, isRemote: summary.isRemote,
            visibility: receiptVisibility ?? summary.visibility, authorName: "",
            drinkName: draft?.title ?? summary.drinkName, contextName: "",
            rating: 0, createdAt: summary.createdAt, caption: nil
        )
    }

    private func track(_ event: MugshotShareAnalyticsEvent, destination: MugshotShareDestination = .more) {
        MugshotShareAnalytics.shared.record(
            event, content: safeContent, destination: destination,
            format: draft?.output == .post ? .post : .story, userID: auth.authenticatedUser?.id
        )
    }

    private func reset() {
        next = nil
        activeExportID = nil
        sheetDismissed = false
        export = nil
        editing = false
        warning = false
        error = nil
        draft = nil
        owner = nil
        requestID = nil
    }

    private func resume() {
        guard owner == account, let choice = next else { return }
        next = nil
        switch choice {
        case .edit:
            editing = true
        case .share:
            requestID = UUID()
        case .open(let destination, let prepared):
            guard prepared.format == .story else { return }
            handedOff = true
            let image = prepared.image
            let package = MugshotSharePackage(
                content: safeContent, storyArtwork: image, postArtwork: image,
                linkPreviewArtwork: image, publicURL: nil
            )
            let visit = summary.visitID
            Task { @MainActor in
                defer { handedOff = false }
                guard owner == account, draft?.source.id == visit else { return }
                track(.destinationTapped, destination: destination)
                do {
                    try await MugshotShareDestinationCoordinator().open(destination, package: package, format: .story)
                    track(.handoffOpened, destination: destination)
                } catch {
                    guard owner == account, draft?.source.id == visit else { return }
                    track(.handoffFailed, destination: destination)
                    self.error = error.localizedDescription
                }
            }
        }
    }
}

private struct CollageActivitySheet: UIViewControllerRepresentable {
    let export: CollageExport
    let onChoose: @MainActor (CollageNextStep) -> Void
    let onComplete: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let edit = CollageAction("Edit collage", "photo.on.rectangle.angled", "edit") { onChoose(.edit) }
        var activities: [UIActivity] = [edit]
        if export.format == .story {
            let coordinator = MugshotShareDestinationCoordinator()
            let providers: [(MugshotShareDestination, String, String)] = [
                (.instagramStory, "instagram-stories", "camera"),
                (.facebookStory, "facebook-stories", "person.2.fill")
            ]
            for (destination, scheme, symbol) in providers {
                guard coordinator.isAvailable(destination),
                      let url = URL(string: "\(scheme)://share"),
                      UIApplication.shared.canOpenURL(url) else { continue }
                activities.append(CollageStoryAction(destination.title + " Stories", symbol, scheme) {
                    onChoose(.open(destination, export))
                })
            }
        }
        let controller = UIActivityViewController(
            activityItems: [CollageImageSource(export)], applicationActivities: activities
        )
        controller.completionWithItemsHandler = { activity, complete, _, _ in
            let localChoice = activity?.rawValue.hasPrefix("co.mugshot.collage.") == true
            guard !localChoice else { return }
            Task { @MainActor in onComplete(complete) }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Metadata is only a preview. Providers receive the rendered pixels and no URL.
private final class CollageImageSource: NSObject, UIActivityItemSource {
    private let export: CollageExport
    init(_ export: CollageExport) { self.export = export }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        export.image
    }
    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        export.image
    }
    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let info = LPLinkMetadata()
        info.title = "\(export.title) · Mugshot"
        info.imageProvider = NSItemProvider(object: export.image)
        info.iconProvider = info.imageProvider
        return info
    }
}

private class CollageAction: UIActivity {
    private let label: String
    let symbol: String
    private let name: String
    private let choose: @MainActor () -> Void

    init(_ title: String, _ symbol: String, _ name: String, choose: @escaping @MainActor () -> Void) {
        label = title
        self.symbol = symbol
        self.name = name
        self.choose = choose
        super.init()
    }
    override class var activityCategory: UIActivity.Category { .action }
    override var activityType: UIActivity.ActivityType? { .init("co.mugshot.collage." + name) }
    override var activityTitle: String? { label }
    override var activityImage: UIImage? { UIImage(systemName: symbol) }
    override func canPerform(withActivityItems activityItems: [Any]) -> Bool {
        activityItems.contains { $0 is UIImage || $0 is CollageImageSource }
    }
    override func perform() {
        Task { @MainActor in
            self.choose()
            self.activityDidFinish(true)
        }
    }
}

private final class CollageStoryAction: CollageAction {
    override class var activityCategory: UIActivity.Category { .share }
    override var activityImage: UIImage? {
        let bounds = CGRect(x: 0, y: 0, width: 68, height: 68)
        let config = UIImage.SymbolConfiguration(pointSize: 35, weight: .medium)
        let icon = UIImage(systemName: symbol, withConfiguration: config)
        return UIGraphicsImageRenderer(size: bounds.size).image { _ in
            UIColor(Color.mugshotMint).setFill()
            UIBezierPath(roundedRect: bounds.insetBy(dx: 3, dy: 3), cornerRadius: 15).fill()
            if let icon {
                icon.withTintColor(UIColor(Color.espressoBrown), renderingMode: .alwaysOriginal)
                    .draw(at: CGPoint(x: (68 - icon.size.width) / 2, y: (68 - icon.size.height) / 2))
            }
        }.withRenderingMode(.alwaysOriginal)
    }
}
