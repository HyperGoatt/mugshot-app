import SwiftUI
import UIKit

struct ProfileShareContent: Equatable {
    struct FavoriteSpot: Equatable, Identifiable {
        let descriptor: String
        let cafeName: String

        var id: String { "\(descriptor)|\(cafeName)" }
    }

    let displayName: String
    let username: String
    let bio: String?
    let location: String?
    let favoriteDrink: String?
    let showsInstagram: Bool
    let showsWebsite: Bool
    let stats: SharedProfileStats
    let favoriteSpots: [FavoriteSpot]
    let bannerURL: String?
    let avatarURL: String?
    let postPhotoURLs: [String]

    init(projection: SharedProfileProjection, sips: [PublicProfileVisit]) {
        let profile = projection.profile
        displayName = Self.safeText(profile.displayName, fallback: "Mugshot friend", limit: 60)
        username = Self.safeUsername(profile.username) ?? "mugshot_friend"
        bio = Self.safeOptionalText(profile.bio, limit: 180)
        location = Self.safeOptionalText(profile.location, limit: 60)
        favoriteDrink = Self.safeOptionalText(profile.favoriteDrink, limit: 60)
        showsInstagram = Self.safeOptionalText(profile.instagramHandle, limit: 80) != nil
        showsWebsite = Self.safeOptionalText(profile.websiteURL, limit: 200) != nil
        stats = projection.stats
        favoriteSpots = projection.favoriteSpots.prefix(3).map {
            FavoriteSpot(
                descriptor: Self.safeText($0.descriptor, fallback: "Favorite", limit: 30),
                cafeName: Self.safeText($0.name, fallback: "Cafe", limit: 70)
            )
        }
        bannerURL = Self.safeRemoteImageURL(profile.bannerURL)
        avatarURL = Self.safeRemoteImageURL(profile.avatarURL)
        postPhotoURLs = sips
            .filter(\.isPublishedOnProfile)
            .sorted(by: Self.isNewerProfileSip)
            .compactMap { sip -> String? in
                if let poster = sip.posterPhotoURL,
                   let trimmedPoster = poster.remoteTrimmedNonEmpty {
                    return trimmedPoster
                }
                if let firstPhoto = sip.photoURLs?.first {
                    return firstPhoto.remoteTrimmedNonEmpty
                }
                return nil
            }
            .compactMap(Self.safePhotoReference)
            .prefix(9)
            .map { $0 }
    }

    var atUsername: String { "@\(username)" }

    var shareMessage: String {
        "Add me on Mugshot — \(atUsername)"
    }

    var linkMetadataTitle: String {
        "Add me on Mugshot · \(atUsername)"
    }

    private static func safeText(_ value: String?, fallback: String, limit: Int) -> String {
        safeOptionalText(value, limit: limit) ?? fallback
    }

    private static func safeOptionalText(_ value: String?, limit: Int) -> String? {
        guard let value else { return nil }
        let collapsed = value
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let bounded = String(collapsed.prefix(limit))
        return bounded.isEmpty ? nil : bounded
    }

    private static func safeUsername(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .drop(while: { $0 == "@" })
        let allowed = trimmed.filter {
            $0.isLetter || $0.isNumber || $0 == "_" || $0 == "."
        }
        let bounded = String(allowed.prefix(40))
        return bounded.isEmpty ? nil : bounded
    }

    private static func safeRemoteImageURL(_ value: String?) -> String? {
        guard let value = safeOptionalText(value, limit: 2_048),
              let url = URL(string: value),
              url.scheme?.lowercased() == "https",
              url.host != nil else { return nil }
        return url.absoluteString
    }

    private static func safePhotoReference(_ value: String?) -> String? {
        guard let value = safeOptionalText(value, limit: 2_048) else { return nil }
        if let storageReference = VisitPhotoStorageReference(storedValue: value) {
            return storageReference.storedValue
        }
        return safeRemoteImageURL(value)
    }

    private static func isNewerProfileSip(
        _ lhs: PublicProfileVisit,
        than rhs: PublicProfileVisit
    ) -> Bool {
        let leftDate = profileSipDate(lhs.createdAt)
        let rightDate = profileSipDate(rhs.createdAt)
        if leftDate != rightDate {
            return leftDate > rightDate
        }
        return lhs.id.uuidString > rhs.id.uuidString
    }

    private static func profileSipDate(_ value: String) -> Date {
        (try? Date(
            value,
            strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        ))
            ?? (try? Date(value, strategy: Date.ISO8601FormatStyle()))
            ?? .distantPast
    }
}

struct ProfileSharePackage {
    let content: ProfileShareContent
    let storyArtwork: UIImage
    let postArtwork: UIImage
    let linkPreviewArtwork: UIImage
    let publicURL: URL

    func artwork(for format: MugshotShareFormat) -> UIImage {
        switch format {
        case .story: return storyArtwork
        case .post: return postArtwork
        }
    }

    @MainActor
    func primaryActivityItems(for format: MugshotShareFormat) -> [Any] {
        [
            artwork(for: format),
            content.shareMessage,
            MugshotShareLinkItemSource(
                url: publicURL,
                previewImage: linkPreviewArtwork,
                title: content.linkMetadataTitle
            ),
        ]
    }
}

struct ProfileSharePresentation: Identifiable {
    let id = UUID()
    let content: ProfileShareContent
    let publicURL: URL
}

@MainActor
struct ProfileShareHubView: View {
    let content: ProfileShareContent
    let publicURL: URL

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var selectedFormat: MugshotShareFormat = .story
    @State private var sharePackage: ProfileSharePackage?
    @State private var systemSharePresentation: ProfileSystemSharePresentation?
    @State private var errorMessage: String?
    @State private var isPreparing = true

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    exportPreview
                    formatPicker
                    canonicalLinkRow
                    if textSize.isAccessibilitySize { bottomAction }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: 590)
                .frame(maxWidth: .infinity)
            }
            if !textSize.isAccessibilitySize {
                bottomAction
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .frame(maxWidth: 626)
                    .frame(maxWidth: .infinity)
            }
        }
        .background(Color.creamWhite)
        .task(id: content.username) { await preparePackage() }
        .alert(
            "Couldn’t prepare this profile",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "Try sharing again.")
        }
        .sheet(item: $systemSharePresentation) { presentation in
            ProfileSystemShareView(items: presentation.items)
        }
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier("profile.shareHub")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Text("Share your profile")
                    .font(.system(.title, design: .serif))
                    .foregroundStyle(Color.espressoBrown)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MugshotIconButton(systemName: "xmark") { dismiss() }
                    .accessibilityLabel("Close profile sharing")
            }
            Text("Anyone with the link can open your public profile. They can keep or reshare this snapshot.")
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var exportPreview: some View {
        MugshotArtworkPreview(
            format: selectedFormat,
            image: sharePackage?.artwork(for: selectedFormat),
            isPreparing: isPreparing,
            description: "\(selectedFormat.title) snapshot of \(content.displayName)’s public profile"
        )
    }

    private var formatPicker: some View {
        MugshotShareChoices(
            title: "Format",
            values: MugshotShareFormat.allCases,
            selection: $selectedFormat,
            label: \.title
        )
    }

    private var canonicalLinkRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(content.shareMessage)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
            Label("Includes the snapshot and a link to this profile.", systemImage: "link")
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var bottomAction: some View {
        Button(action: presentSystemShare) {
            Group {
                if isPreparing {
                    ProgressView("Preparing…")
                } else {
                    Label("Share profile", systemImage: "square.and.arrow.up")
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(isPreparing || sharePackage == nil)
        .accessibilityHint("Opens the share sheet with the snapshot and profile link")
    }

    private func preparePackage() async {
        isPreparing = true
        let images = await ProfileShareRemoteImageLoader.load(content: content)
        guard !Task.isCancelled else { return }
        let story = renderArtwork(format: .story, images: images)
        let post = renderArtwork(format: .post, images: images)
        let preview = renderLinkPreview(images: images)
        guard let story, let post, let preview else {
            isPreparing = false
            errorMessage = "Mugshot couldn’t build the public profile snapshot."
            return
        }
        sharePackage = ProfileSharePackage(
            content: content,
            storyArtwork: story,
            postArtwork: post,
            linkPreviewArtwork: preview,
            publicURL: publicURL
        )
        isPreparing = false
    }

    private func renderArtwork(
        format: MugshotShareFormat,
        images: ProfileShareLoadedImages
    ) -> UIImage? {
        let size = format.pixelSize
        let artwork = ProfileShareArtworkView(content: content, images: images, format: format)
            .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = 1
        renderer.isOpaque = true
        return renderer.uiImage
    }

    private func renderLinkPreview(images: ProfileShareLoadedImages) -> UIImage? {
        let size = CGSize(width: 1_200, height: 630)
        let artwork = ProfileShareLinkPreviewView(content: content, images: images)
            .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = 1
        renderer.isOpaque = true
        return renderer.uiImage
    }

    private func presentSystemShare() {
        guard let sharePackage else {
            errorMessage = "Mugshot is still building the public profile snapshot."
            return
        }
        systemSharePresentation = ProfileSystemSharePresentation(
            items: sharePackage.primaryActivityItems(for: selectedFormat)
        )
    }
}

struct ProfileShareLoadedImages {
    let banner: UIImage?
    let avatar: UIImage?
    let posts: [UIImage?]

    static let empty = ProfileShareLoadedImages(banner: nil, avatar: nil, posts: [])
}

@MainActor
enum ProfileShareRemoteImageLoader {
    static func load(content: ProfileShareContent) async -> ProfileShareLoadedImages {
        let urls = [content.bannerURL, content.avatarURL] + content.postPhotoURLs.map(Optional.some)
        let data = await withTaskGroup(of: (Int, Data?).self, returning: [Data?].self) { group in
            for (index, value) in urls.enumerated() {
                group.addTask { (index, await remoteData(value)) }
            }
            var results = Array<Data?>(repeating: nil, count: urls.count)
            for await (index, value) in group {
                results[index] = value
            }
            return results
        }
        let images = data.map { $0.flatMap(UIImage.init(data:)) }
        return ProfileShareLoadedImages(
            banner: images.indices.contains(0) ? images[0] : nil,
            avatar: images.indices.contains(1) ? images[1] : nil,
            posts: Array(images.dropFirst(2))
        )
    }

    private nonisolated static func remoteData(_ value: String?) async -> Data? {
        guard let value else { return nil }
        let url: URL
        do {
            url = try await VisitPhotoAccessService.shared.resolvedURL(for: value)
        } catch {
            return nil
        }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        guard let (data, response) = try? await session.data(for: request),
              !Task.isCancelled,
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              data.count <= 20_000_000 else { return nil }
        return data
    }
}

struct ProfileShareArtworkView: View {
    let content: ProfileShareContent
    let images: ProfileShareLoadedImages
    let format: MugshotShareFormat

    var body: some View {
        let output = format.pixelSize
        let logicalWidth: CGFloat = 390
        let scale = output.width / logicalWidth
        let logicalHeight = output.height / scale

        ZStack(alignment: .topLeading) {
            Color.creamWhite
            ProfileShareSnapshotCanvas(
                content: content,
                images: images,
                logicalHeight: logicalHeight
            )
            .frame(width: logicalWidth, height: logicalHeight)
            .scaleEffect(scale, anchor: .topLeading)
        }
        .frame(width: output.width, height: output.height)
        .clipped()
    }
}

private struct ProfileShareSnapshotCanvas: View {
    let content: ProfileShareContent
    let images: ProfileShareLoadedImages
    let logicalHeight: CGFloat

    // Fixed output in points. The shorter Post also needs room for two-line
    // cafe names and the link footer below the public profile controls.
    private var isPost: Bool { logicalHeight < 500 }

    var body: some View {
        ZStack {
            Color.creamWhite
            GeometryReader { canvas in
                VStack(alignment: .leading, spacing: 0) {
                    profileHeader
                    if !content.favoriteSpots.isEmpty {
                        favoriteSpots
                            .padding(.top, isPost ? 12 : 18)
                    }
                    tabRail
                        .padding(.top, isPost ? 10 : 14)
                    postGrid
                }
                .frame(width: canvas.size.width, alignment: .topLeading)
            }
        }
        .overlay(alignment: .bottom) { marketingFooter }
        .frame(width: 390, height: logicalHeight)
        .clipped()
    }

    private var profileHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottom) {
                shareBanner
                    .frame(height: isPost ? 96 : 112)
                    .clipped()

                LinearGradient(
                    colors: [.clear, Color.espressoBrown.opacity(0.16)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                HStack(alignment: .bottom, spacing: 14) {
                    shareAvatar
                        .frame(width: isPost ? 88 : 104, height: isPost ? 88 : 104)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.creamWhite, lineWidth: 5))
                        .shadow(color: .black.opacity(0.14), radius: 16, y: 7)
                        .offset(y: isPost ? 28 : 46)

                    statisticsDock
                        .offset(y: isPost ? 18 : 30)
                }
                .padding(.horizontal, 18)
            }

            VStack(alignment: .leading, spacing: isPost ? 5 : 8) {
                Text(content.displayName)
                    .mugshotDisplay(size: 32)
                    .foregroundStyle(Color.espressoBrown)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Text(content.atUsername)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.secondaryText)

                if let bio = content.bio {
                    Text(bio)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.espressoBrown)
                        .lineLimit(2)
                }

                detailRail
            }
            .padding(.horizontal, 18)
            .padding(.top, isPost ? 38 : 58)
        }
    }

    @ViewBuilder
    private var shareBanner: some View {
        if let banner = images.banner {
            Image(uiImage: banner)
                .resizable()
                .scaledToFill()
        } else {
            LinearGradient(
                colors: [Color.mugshotMint.opacity(0.72), Color.sandBeige],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    @ViewBuilder
    private var shareAvatar: some View {
        if let avatar = images.avatar {
            Image(uiImage: avatar)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Color.mugshotMint
                Text(String(content.displayName.prefix(1)).uppercased())
                    .font(.system(size: 38, weight: .bold, design: .serif))
                    .foregroundStyle(Color.espressoBrown)
            }
        }
    }

    private var statisticsDock: some View {
        HStack(spacing: 0) {
            shareStat("Friends", value: content.stats.friends)
            Divider().frame(height: 36)
            shareStat("Sips", value: content.stats.sips)
            Divider().frame(height: 36)
            shareStat("Cafes", value: content.stats.cafes)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Color.foamWhite.opacity(0.97), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.9), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
    }

    private func shareStat(_ title: String, value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.system(size: 19, weight: .bold, design: .serif))
                .monospacedDigit()
            Text(title)
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(Color.espressoBrown)
        .frame(maxWidth: .infinity, minHeight: 40)
    }

    @ViewBuilder
    private var detailRail: some View {
        let hasDetails = content.location != nil
            || content.favoriteDrink != nil
            || content.showsInstagram
            || content.showsWebsite
        if hasDetails {
            HStack(spacing: 14) {
                if let location = content.location {
                    Label(location, systemImage: "mappin.and.ellipse")
                        .lineLimit(1)
                }
                if let favoriteDrink = content.favoriteDrink {
                    Label(favoriteDrink, systemImage: "cup.and.saucer.fill")
                        .lineLimit(1)
                }
                if content.showsInstagram {
                    Label("Instagram", systemImage: "camera")
                }
                if content.showsWebsite {
                    Label("Website", systemImage: "globe")
                }
            }
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Color.mugshotSageText)
            .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
        }
    }

    private var favoriteSpots: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Favorite Spots")
                .mugshotDisplay(size: 21)
                .foregroundStyle(Color.espressoBrown)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(content.favoriteSpots.enumerated()), id: \.element.id) { index, spot in
                    if index > 0 {
                        Divider()
                            .frame(height: 42)
                            .padding(.horizontal, 9)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(spot.descriptor)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.mugshotSageText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(spot.cafeName)
                            .font(.system(size: 13, weight: .bold, design: .serif))
                            .foregroundStyle(Color.espressoBrown)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .topLeading)
                }
            }
        }
        .padding(.horizontal, 18)
    }

    private var tabRail: some View {
        HStack(spacing: 0) {
            ForEach(SharedProfileTab.allCases) { tab in
                VStack(spacing: 9) {
                    Image(systemName: tab.systemImage)
                        .font(.system(size: 19, weight: tab == .mugshots ? .semibold : .regular))
                    Capsule()
                        .fill(tab == .mugshots ? Color.mugshotSage : .clear)
                        .frame(height: 3)
                }
                .foregroundStyle(tab == .mugshots ? Color.mugshotSage : Color.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 52)
            }
        }
        .padding(.horizontal, 12)
        .background(Color.foamWhite)
        .overlay(alignment: .top) { Divider() }
    }

    private var postGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 1), count: 3)
        return LazyVGrid(columns: columns, spacing: 1) {
            ForEach(0..<max(6, images.posts.count), id: \.self) { index in
                Group {
                    if images.posts.indices.contains(index), let image = images.posts[index] {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            Color.sandBeige.opacity(index.isMultiple(of: 2) ? 0.58 : 0.34)
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(Color.mugshotSage.opacity(0.68))
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 172)
                .clipped()
            }
        }
    }

    private var marketingFooter: some View {
        HStack(spacing: 11) {
            Image("MugshotAppIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text("Add me on Mugshot")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.espressoBrown)
                Text(content.atUsername)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.mugshotSageText)
            }
            Spacer()
            Text("mugshotapp.co")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.secondaryText)
        }
        .padding(.horizontal, 18)
        .frame(height: 58)
        .background(Color.foamWhite.opacity(0.98))
        .overlay(alignment: .top) { Divider() }
    }
}

struct ProfileShareLinkPreviewView: View {
    let content: ProfileShareContent
    let images: ProfileShareLoadedImages

    var body: some View {
        ZStack {
            Color.creamWhite
            HStack(spacing: 30) {
                VStack(alignment: .leading, spacing: 28) {
                    HStack {
                        Image("MugshotAppIcon").resizable().frame(width: 68, height: 68).clipShape(RoundedRectangle(cornerRadius: 16))
                        Text("Mugshot").font(.system(size: 34, weight: .bold, design: .serif))
                    }
                    VStack(alignment: .leading, spacing: 22) {
                        Text("Add me on Mugshot").font(.system(size: 52, design: .serif))
                        Text(content.atUsername).font(.system(size: 36, weight: .semibold)).minimumScaleFactor(0.6).lineLimit(1)
                        Text("Coffee tastes better with friends.").font(.system(size: 24))
                    }
                    .padding(36).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 36))
                    Text("mugshotapp.co").font(.system(size: 24))
                }.frame(width: 680)
                Image("MugsyNoFriends").resizable().scaledToFit().frame(width: 390, height: 470)
            }.padding(40).foregroundStyle(Color.espressoBrown)
        }
    }

    @ViewBuilder
    private var avatar: some View {
        if let avatar = images.avatar {
            Image(uiImage: avatar).resizable().scaledToFill()
        } else {
            ZStack {
                Color.mugshotMint
                Text(String(content.displayName.prefix(1)).uppercased())
                    .font(.system(size: 36, weight: .bold, design: .serif))
                    .foregroundStyle(Color.espressoBrown)
            }
        }
    }

    @ViewBuilder
    private var coverPhoto: some View {
        if let image = images.posts.compactMap({ $0 }).first ?? images.banner {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            LinearGradient(
                colors: [Color.mugshotMint.opacity(0.72), Color.sandBeige],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

private struct ProfileSystemSharePresentation: Identifiable {
    let id = UUID()
    let items: [Any]
}

private struct ProfileSystemShareView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
