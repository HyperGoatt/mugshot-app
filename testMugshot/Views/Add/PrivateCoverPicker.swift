import SwiftUI
import PhotosUI

@MainActor
final class PrivateCoverChanges: ObservableObject {
    static let shared = PrivateCoverChanges()
    @Published var revision = 0
}

/// The only surface that may display a private source cover. Keep this
/// out of posts, shared lists, collages, widgets and generic image caches.
struct PrivateCoverFace<Photo: View, Empty: View>: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let target: PrivateCoverTarget
    let hasPhoto: Bool
    var wide = false
    @ViewBuilder let photo: () -> Photo
    @ViewBuilder let empty: () -> Empty
    @ObservedObject private var changes = PrivateCoverChanges.shared
    @State private var loaded: String?
    @State private var hidden = false
    @State private var ownerPhoto: UIImage?

    private var isRecipe: Bool {
        if case .recipe = target { return true }
        return false
    }

    private var key: String { "\(store.scope.defaultsComponent).\(target.key).\(changes.revision)" }

    var body: some View {
        Group {
            if loaded != key || hidden {
                empty()
            } else if let ownerPhoto {
                PrivateCoverBitmap(image: ownerPhoto, wide: wide, credit: "Your cover")
            } else if hasPhoto && isRecipe {
                photo()
            } else {
                #if DEBUG
                SocialCoverPreview(target: target, owner: store.scope, wide: wide) {
                    if hasPhoto { photo() } else { empty() }
                }
                #else
                if hasPhoto { photo() } else { empty() }
                #endif
            }
        }
        .task(id: key) {
            let expected = key
            let scope = store.scope
            let files = PrivateCoverFiles(root: store.directory(scope))
            let choice = await Task.detached(priority: .utility) { [target] in files.choice(for: target) }.value
            guard !Task.isCancelled, key == expected, store.scope == scope else { return }
            if case .ownerPhoto(let data) = choice { ownerPhoto = UIImage(data: data) }
            else { ownerPhoto = nil }
            hidden = choice == .hidden
            loaded = expected
        }
    }
}

private struct PrivateCoverBitmap: View {
    let image: UIImage
    let wide: Bool
    let credit: String

    var body: some View {
        if wide {
            VStack(alignment: .leading, spacing: 6) {
                Color.sandBeige.frame(height: 214)
                    .overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                Text(credit).font(.caption).foregroundStyle(Color.roastBrown)
            }.padding(.horizontal, 18)
        } else {
            Image(uiImage: image).resizable().scaledToFill()
        }
    }
}

#if DEBUG
private struct SocialCoverPreview<Empty: View>: View {
    let target: PrivateCoverTarget
    let owner: LocalAccountScope
    let wide: Bool
    @ViewBuilder let fallback: () -> Empty
    @ObservedObject private var gallery = SocialPosterGallery.shared
    @ObservedObject private var imports = SocialImportCenter.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let image = gallery.displayedCover(target, owner: owner) {
                let source = gallery.available(target, owner: owner)
                let label = [source?.creator, source?.platform].compactMap { $0 }.joined(separator: " · ")
                PrivateCoverBitmap(image: image, wide: wide, credit: label)
                    .accessibilityLabel("Private cover on this iPhone · " + label)
            } else { fallback() }
        }
        .onAppear {
            if phase == .active, imports.owner == owner { gallery.redisplay(target, owner: owner) }
        }
        .task(id: "\(target.key).\(owner.defaultsComponent).\(phase).\(imports.tickets.count).\(gallery.revision)") {
            guard phase == .active, imports.owner == owner else { return }
            gallery.request(target, owner: owner)
        }
    }
}
#endif

struct PrivateCoverPicker: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    private let target: PrivateCoverTarget
    @State private var owner: LocalAccountScope
    @Environment(\.scenePhase) private var phase
    private let suggestedPhoto: String?
    private let cafeName: String?
    private let cafePhoto: String?
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Option = .automatic
    @State private var selectedCafePhoto = false
    @State private var initial: PrivateCoverFiles.Choice?
    @State private var original: RecipeCollection.Cover?
    @State private var chosen: PhotosPickerItem?
    @State private var newPhoto: Data?
    @State private var busy = false
    @State private var errorText: String?
    #if DEBUG
    @ObservedObject private var gallery = SocialPosterGallery.shared
    @ObservedObject private var imports = SocialImportCenter.shared
    #endif

    private enum Option: Hashable {
        case automatic, original, existing, file(String), photo, none
        #if DEBUG
        case preview(ObjectIdentifier)
        #endif
    }
    private struct Row: Identifiable {
        var id: Option
        var name: String
        var detail: String
    }

    init(store: HomeRecipeWorkspaceStore, recipeID: UUID, suggestedPhoto: String? = nil) {
        self.store = store
        _owner = State(initialValue: store.scope)
        target = .recipe(recipeID)
        self.suggestedPhoto = suggestedPhoto
        cafeName = nil
        cafePhoto = nil
    }

    init(cafe: Cafe, photo: String?) {
        let store = HomeRecipeWorkspaceStore.shared
        self.store = store
        _owner = State(initialValue: store.scope)
        target = .cafe(cafe.id)
        suggestedPhoto = nil
        cafeName = cafe.consumerDisplayName
        cafePhoto = photo
    }

    private var files: PrivateCoverFiles { PrivateCoverFiles(root: store.directory(owner)) }
    private var cover: RecipeCollection.Cover? {
        guard case .recipe(let id) = target else { return nil }
        return store.workspace.library.covers[id.uuidString]
    }

    private var rows: [Row] {
        var values: [Row] = []
        if case .recipe(let id) = target {
            if cover?.original != nil {
                values.append(Row(id: .original, name: "Original photo", detail: "In your library"))
            }
            if cover?.personal != nil {
                values.append(Row(id: .existing, name: "Current photo", detail: "Chosen by you"))
            }
            var seen = Set<String>()
            for cup in store.workspace.cups(for: id) {
                for photo in cup.photoNames where seen.insert(photo).inserted {
                    values.append(Row(id: .file(photo), name: "My sip · " + cup.createdAt.formatted(date: .abbreviated, time: .omitted),
                                      detail: cup.name))
                }
            }
            for batch in store.workspace.batches(for: id) {
                guard let file = batch.photoName, seen.insert(file).inserted else { continue }
                values.append(Row(id: .file(file), name: "My batch · " + batch.createdAt.formatted(date: .abbreviated, time: .omitted),
                                  detail: batch.yield))
            }
        } else {
            if cafePhoto != nil {
                values.append(Row(id: .automatic, name: "Cafe photo", detail: "From Mugshot"))
            }
            if case .ownerPhoto = initial { values.append(Row(id: .existing, name: "Current photo", detail: "Chosen by you")) }
        }
        #if DEBUG
        if cover?.original == nil, let source = gallery.available(target, owner: owner) {
            let label = [source.creator, source.platform].compactMap { $0 }.joined(separator: " · ")
            for (index, image) in gallery.choices(target, owner: owner).enumerated() {
                values.append(Row(id: .preview(ObjectIdentifier(image)), name: index == 0 ? "Post cover" : "From this post",
                                  detail: label + " · On this iPhone"))
            }
        }
        #endif
        if newPhoto != nil { values.append(Row(id: .photo, name: "My photo", detail: "Chosen from Photos")) }
        values.append(Row(id: .none, name: cafeName == nil ? "Use Mugsy" : "No photo", detail: "Keep the name and details"))
        return values
    }

    @ViewBuilder private func artwork(_ option: Option) -> some View {
        if option == .automatic, let cafePhoto {
            if CafePhotoSelection.isRemotePhotoReference(cafePhoto) {
                RemotePhotoImageView(urlString: cafePhoto, placeholderSystemName: "photo", contentMode: .fill)
            } else { PhotoImageView(photoPath: cafePhoto, contentMode: .fill) }
        } else if case .file(let name) = option {
            OwnerCoverFile(name: name, owner: owner, store: store)
        } else if option == .original, let name = cover?.original {
            OwnerCoverFile(name: name, owner: owner, store: store)
        } else if option == .existing, let name = cover?.personal {
            OwnerCoverFile(name: name, owner: owner, store: store)
        } else if let image = transient(option) {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Image("MugsyPoseGuide").resizable().scaledToFit().padding(6)
        }
    }

    private func transient(_ option: Option) -> UIImage? {
        switch option {
        case .existing:
            if case .ownerPhoto(let data) = initial { return UIImage(data: data) }
        case .photo: return newPhoto.flatMap { UIImage(data: $0) }
        #if DEBUG
        case .preview(let key): return gallery.choices(target, owner: owner).first { ObjectIdentifier($0) == key }
        #endif
        default: break
        }
        return nil
    }

    private var heading: String {
        cafeName ?? store.workspace.record(target.id)?.displayName ?? "Recipe"
    }

    private var missingOriginal: Bool {
        guard cafePhoto == nil, cover?.original == nil else { return false }
        #if DEBUG
        return gallery.choices(target, owner: owner).isEmpty
        #else
        return true
        #endif
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if owner == store.scope {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(heading).mugshotDisplay(size: 28)
                        Color.sandBeige.frame(height: 186).overlay { artwork(selected) }
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                        Label("Only you see this choice. Your posts stay the same.", systemImage: "lock")
                            .font(.footnote).foregroundStyle(Color.roastBrown)
                        if missingOriginal {
                            Text(cafeName == nil ? "No usable photo came with this recipe. You can add one later."
                                 : "No verified photo for this location. You can add one later.")
                                .font(.subheadline).foregroundStyle(Color.roastBrown)
                        }
                        #if DEBUG
                        if cover?.original == nil, gallery.choices(target, owner: owner).isEmpty,
                           gallery.available(target, owner: owner) != nil {
                            if gallery.isLoading(target) { ProgressView("Checking the original post…") }
                            else {
                                Button("Check for a post cover") {
                                    gallery.request(target, owner: owner, explicit: true)
                                }.frame(minHeight: 44)
                            }
                        }
                        #endif
                        LazyVStack(spacing: 0) {
                            ForEach(rows) { row in
                                Button {
                                    selected = row.id
                                    selectedCafePhoto = row.id == .automatic
                                } label: {
                                    HStack(spacing: 12) {
                                        Color.sandBeige.frame(width: 58, height: 64)
                                            .overlay { artwork(row.id) }.clipShape(RoundedRectangle(cornerRadius: 12))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(row.name).font(.headline)
                                            Text(row.detail).font(.footnote).foregroundStyle(Color.roastBrown)
                                        }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                        Spacer()
                                        Image(systemName: selected == row.id ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(Color.mugshotSageText).font(.title2)
                                    }.padding(.vertical, 10).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selected == row.id ? .isSelected : [])
                            }
                        }.padding(.horizontal, 14).sipReviewCard(radius: 20)
                        PhotosPicker(selection: $chosen, matching: .images) {
                            Label("Choose my own photo", systemImage: "photo.badge.plus")
                        }.buttonStyle(SecondaryButtonStyle())
                        if let errorText { Text(errorText).font(.footnote).foregroundStyle(Color.roastBrown) }
                    }
                    .padding(18).frame(maxWidth: 620)
                }
            }
            .background(Color.creamWhite)
            .navigationTitle("Cover photo").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { Task { await save() } }.disabled(busy || initial == nil)
                }
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .onChange(of: store.scope) { _, scope in if scope != owner { dismiss() } }
            .task {
                guard owner == store.scope, initial == nil else { return }
                let choice = files.choice(for: target)
                initial = choice
                original = cover
                if let suggestedPhoto, rows.contains(where: { $0.id == .file(suggestedPhoto) }) {
                    selected = .file(suggestedPhoto)
                } else if choice == .hidden { selected = .none }
                else if rows.contains(where: { $0.id == .existing }) { selected = .existing }
                else if cover?.original != nil { selected = .original }
                #if DEBUG
                if phase == .active { gallery.redisplay(target, owner: owner) }
                if selected == .automatic, let image = gallery.displayedCover(target, owner: owner) { selected = .preview(ObjectIdentifier(image)) }
                #endif
            }
            #if DEBUG
            .task(id: "\(phase).\(imports.tickets.count).\(gallery.revision)") {
                guard phase == .active, owner == store.scope, cover?.current == nil else { return }
                gallery.request(target, owner: owner)
                if case .preview = selected, transient(selected) == nil { selected = .automatic }
                if selected == .automatic, !selectedCafePhoto, let image = gallery.displayedCover(target, owner: owner) {
                    selected = .preview(ObjectIdentifier(image))
                }
            }
            #endif
            .task(id: chosen) {
                guard let chosen else { return }
                busy = true
                defer { busy = false }
                do {
                    guard let data = try await chosen.loadTransferable(type: Data.self) else { throw RecipeImportError.unreadable }
                    let bytes = try await RecipeSourceLoader.cover(data)
                    guard !Task.isCancelled, store.scope == owner else { return }
                    newPhoto = bytes
                    selected = .photo
                    errorText = nil
                } catch { errorText = "This photo couldn’t be opened. Try another." }
            }
        }
    }

    private func save() async {
        guard !busy, let initial, owner == store.scope else { return }
        busy = true
        defer { busy = false }
        do {
            guard cover == original, files.choice(for: target) == initial else { throw HomeRecipeWorkspaceError.conflict }
            var preference: PrivateCoverFiles.Choice = .automatic
            var replacement: Data?
            var replace = false
            switch selected {
            case .none: preference = .hidden
            case .automatic: break
            case .existing: if case .ownerPhoto = initial { preference = initial }
            case .original: replace = true
            case .photo:
                guard let newPhoto else { throw RecipeImportError.unreadable }
                if cafeName != nil { preference = .ownerPhoto(newPhoto) }
                else { replacement = newPhoto; replace = true }
            case .file(let name):
                guard rows.contains(where: { $0.id == selected }), let image = store.photo(name),
                      let bytes = image.jpegData(compressionQuality: 0.86) else { throw RecipeImportError.unreadable }
                replacement = bytes
                replace = true
            #if DEBUG
            case .preview(let key):
                guard gallery.promote(key, for: target, owner: owner) else { throw RecipeImportError.unavailable }
                replace = cover?.personal != nil
            #endif
            }
            if replace {
                try await store.replaceCover(replacement, for: target.id, owner: owner)
                Task { if owner == store.scope { await store.synchronize() } }
            }
            guard owner == store.scope else { throw RecipeImportError.changedAccount }
            try files.save(preference, for: target)
            #if DEBUG
            switch selected {
            case .preview: break
            case .automatic where !selectedCafePhoto: break
            default: gallery.forget(target, owner: owner)
            }
            #endif
            PrivateCoverChanges.shared.revision &+= 1
            dismiss()
        } catch {
            errorText = "The cover couldn’t be saved. Reopen this page to see the latest photos."
        }
    }
}

private struct OwnerCoverFile: View {
    let name: String
    let owner: LocalAccountScope
    @ObservedObject var store: HomeRecipeWorkspaceStore
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image("MugsyPoseGuide").resizable().scaledToFit() }
        }
        .task(id: name) {
            image = nil
            guard owner == store.scope, URL(fileURLWithPath: name).lastPathComponent == name else { return }
            let path = store.directory(owner).appendingPathComponent(name)
            let thumbnail = await Task.detached(priority: .utility) {
                guard let data = try? Data(contentsOf: path) else { return nil as CGImage? }
                return try? RecipeSourceLoader.thumbnail(data, size: 720)
            }.value
            guard !Task.isCancelled, store.scope == owner, let thumbnail else { return }
            image = UIImage(cgImage: thumbnail)
        }
    }
}
