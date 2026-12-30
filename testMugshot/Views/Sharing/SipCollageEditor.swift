import Photos
import SwiftUI

struct SipCollageEditor: View {
    private enum Panel: Identifiable {
        case photos, details, format, sips, crop(Int)

        var id: String {
            switch self {
            case .photos: "photos"
            case .details: "details"
            case .format: "format"
            case .sips: "sips"
            case .crop(let index): "crop-\(index)"
            }
        }
    }

    private struct Owner: Equatable {
        let signedIn: UUID?
        let local: UUID?
    }

    @EnvironmentObject private var auth: AppAuthModel
    @EnvironmentObject private var data: DataManager
    @State private var openingOwner: Owner?
    @State private var invalidated = false
    @State private var draft: SipCollageDraft
    @State private var preview: UIImage?
    @State private var revision = 0
    @State private var panel: Panel?
    @State private var openingSips = false
    @State private var saveID: UUID?
    private var saving: Bool { saveID != nil }
    private var owner: Owner {
        Owner(signedIn: auth.authenticatedUser?.id, local: data.appData.currentUser?.id)
    }
    private var active: Bool { !invalidated && openingOwner == owner }
    @State private var message: String?
    private let finish: (SipCollageDraft?) -> Void

    init(initial: SipCollageDraft, finish: @escaping (SipCollageDraft?) -> Void) {
        _draft = State(initialValue: initial)
        self.finish = finish
    }

    var body: some View {
        VStack(spacing: 12) {
            header
            artwork
            if !draft.grouped && !draft.selected.isEmpty {
                Text("Tap a photo to crop it or change the cover.")
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                    .multilineTextAlignment(.center)
            }
            styles
            toolbar
        }
        .frame(maxWidth: 590)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.creamWhite.ignoresSafeArea())
        .foregroundStyle(Color.espressoBrown)
        .buttonStyle(.plain)
        .tint(.mugshotSageText)
        .disabled(saving || invalidated)
        .onAppear { if openingOwner == nil { openingOwner = owner } }
        .onChange(of: owner) { invalidate() }
        .onReceive(NotificationCenter.default.publisher(for: .mugshotSafetyAccessChanged)) { _ in
            invalidate()
        }
        .onDisappear { saveID = nil }
        .task(id: saveID) {
            if let id = saveID { await saveImage(id: id) }
        }
        .task(id: revision) {
            let snapshot = draft
            let image = await Task.detached(priority: .userInitiated) { snapshot.artwork(width: 756) }.value
            guard !Task.isCancelled, active else { return }
            preview = image
        }
        .sheet(item: $panel, onDismiss: {
            if openingSips {
                openingSips = false
                panel = .sips
            } else {
                revision += 1
            }
        }) { active in
            panelContent(active)
                .presentationDragIndicator(.visible)
                .presentationBackground(Color.creamWhite)
                .foregroundStyle(Color.espressoBrown)
                .tint(.mugshotSageText)
        }
        .alert(message ?? "", isPresented: Binding(
            get: { message != nil }, set: { if !$0 { message = nil } }
        )) {
            Button("OK") {}
        }
    }

    private var header: some View {
        HStack {
            Button { if active { finish(nil) } } label: {
                Image(systemName: "chevron.left").font(.headline)
                    .frame(width: 42, height: 42)
                    .background(.white, in: Circle())
                    .shadow(color: Color.espressoBrown.opacity(0.08), radius: 4, y: 2)
            }
            .accessibilityLabel("Cancel editing")
            Spacer()
            Button("Done") { if active { finish(draft) } }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .frame(height: 40)
                .foregroundStyle(Color.white)
                .background(Color.mugshotSageText, in: Capsule())
                .accessibilityIdentifier("collage.done")
        }
        .frame(minHeight: 48)
        .overlay {
            Text("Edit collage")
                .font(.system(size: 26, design: .serif))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 86)
                .allowsHitTesting(false)
        }
    }

    private var frames: [CGRect] {
        guard !draft.grouped, !draft.selected.isEmpty else { return [] }
        return SipCollageRenderer.frames(items: draft.items, style: draft.style, format: draft.output)
    }

    private var artwork: some View {
        GeometryReader { proxy in
            let original = draft.output.pixelSize
            let scale = min(proxy.size.width / original.width, proxy.size.height / original.height)
            let width = original.width * scale
            let height = original.height * scale
            ZStack(alignment: .topLeading) {
                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .accessibilityLabel("\(draft.title), \(draft.items.count) images")
                } else {
                    Color.sandBeige.overlay { ProgressView() }
                }
                ForEach(Array(frames.enumerated()), id: \.offset) { index, rect in
                    Button { panel = .crop(index) } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .frame(width: rect.width * scale, height: rect.height * scale)
                    .offset(x: rect.minX * scale, y: rect.minY * scale)
                    .accessibilityLabel("Adjust photo \(index + 1)")
                    .accessibilityIdentifier("collage.crop.\(index)")
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: draft.output == .story ? 29 : 18))
            .shadow(color: Color.espressoBrown.opacity(0.15), radius: 10, y: 4)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }

    @ViewBuilder private var styles: some View {
        if draft.grouped {
            Label("\(draft.sources.count) sips · One cover each", systemImage: "photo.stack")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.roastBrown)
                .frame(minHeight: 38)
        } else if !draft.selected.isEmpty {
            HStack(spacing: 8) {
                ForEach(SipCollageStyle.allCases.filter { $0 != .prints || draft.selected.count > 1 }) { style in
                    Button {
                        draft.style = style
                        revision += 1
                    } label: {
                        HStack(spacing: 6) {
                            if style == .receipt { Image(systemName: "sparkles") }
                            Text(style.rawValue.capitalized)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 18)
                        .frame(minHeight: 38)
                        .background(draft.style == style ? Color.mugshotMint : Color.white, in: Capsule())
                        .overlay { Capsule().stroke(Color.espressoBrown.opacity(0.08), lineWidth: 0.7) }
                    }
                    .accessibilityAddTraits(draft.style == style ? .isSelected : [])
                    .accessibilityIdentifier("collage.style.\(style.rawValue)")
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 2) {
            if draft.grouped {
                tool("Sips (\(draft.sources.count))", "plus") { panel = .sips }
            } else if draft.source.photos.count > 1 {
                tool("Photos (\(draft.selected.count))", "photo.stack") { panel = .photos }
            } else if !draft.selected.isEmpty {
                tool("Crop", "crop") { panel = .crop(0) }
            }
            tool("Details", "slider.horizontal.3") { panel = .details }
            if !draft.grouped {
                tool(draft.output == .story ? "Story · 9:16" : "Post · 4:5", "rectangle.portrait.on.rectangle.portrait") {
                    panel = .format
                }
            }
            tool(saving ? "Saving…" : "Save image", "square.and.arrow.down", primary: true) { save() }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 12)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 26))
        .shadow(color: Color.espressoBrown.opacity(0.07), radius: 8, y: 3)
    }

    private func tool(_ title: String, _ symbol: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 42, height: 42)
                    .foregroundStyle(primary ? Color.mugshotSageText : Color.roastBrown)
                    .background(primary ? Color.mugshotMint.opacity(0.24) : Color.creamWhite, in: Circle())
                Text(title).font(.system(size: 12.5, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }

    @ViewBuilder private func panelContent(_ active: Panel) -> some View {
        switch active {
        case .photos:
            SipCollagePhotos(draft: $draft)
        case .details:
            SipCollageDetails(draft: $draft) {
                openingSips = true
                panel = nil
            }
        case .format:
            SipCollageSizePicker(draft: $draft)
        case .crop(let index):
            if frames.indices.contains(index), draft.selected.indices.contains(index) {
                SipCollageAdjustment(draft: $draft, index: index, frame: frames[index])
            }
        case .sips:
            SipCollageSips(draft: $draft)
        }
    }

    private func invalidate() {
        invalidated = true
        saveID = nil
        preview = nil
        openingSips = false
        panel = nil
    }

    private func save() {
        guard active, !saving else { return }
        saveID = UUID()
    }

    private func canSave(_ id: UUID) -> Bool {
        !Task.isCancelled && saveID == id && active
    }

    private func saveImage(id: UUID) async {
        guard canSave(id) else { return }
        defer { if saveID == id { saveID = nil } }
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard canSave(id) else { return }
        guard access == .authorized || access == .limited else {
            message = "Allow Mugshot to add photos in Settings to save this image."
            return
        }
        let snapshot = draft
        let data = await Task.detached(priority: .userInitiated) { snapshot.artwork().pngData() }.value
        guard let png = data else {
            if canSave(id) { message = "Couldn’t prepare the image. Try again." }
            return
        }
        // Neither permission prompts nor UIKit rendering respond to cancellation.
        // Validate this exact save and owner again before the irreversible write.
        guard canSave(id) else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
            }
            if canSave(id) { message = "Saved to Photos" }
        } catch {
            if canSave(id) { message = "Couldn’t save the image. Try again." }
        }
    }
}
