//
//  PhotoImageView.swift
//  testMugshot
//
//  Created by Joseph Rosso on 11/14/25.
//

import SwiftUI

/// No illustration while a referenced photo is loading or unavailable. The
/// media bounds belong to the caller and stay the same across all phases.
struct SipPhotoStatus: View {
    let unavailable: Bool

    var body: some View {
        Rectangle()
            .fill(Color.sandBeige.opacity(0.72))
            .overlay {
                if unavailable {
                    ViewThatFits(in: .vertical) {
                        VStack(spacing: 6) {
                            icon
                            Text("Photo unavailable")
                                .font(.footnote.weight(.medium))
                                .multilineTextAlignment(.center)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(8)
                        icon
                    }
                    .foregroundStyle(Color.roastBrown)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.mugshotSageText)
                }
            }
            .accessibilityRepresentation {
                Rectangle()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(unavailable ? "Photo unavailable" : "Loading photo")
            }
    }

    private var icon: some View {
        Image(systemName: "exclamationmark.triangle")
            .font(.title3)
    }
}

/// Bind the image's accessible area to the same crop as its visible
/// pixels. A scaled-to-fill Image can be larger than its clipped frame.
struct SipPhotoContent: View {
    let image: UIImage
    let contentMode: ContentMode

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .aspectRatio(contentMode: contentMode)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .clipped()
            .contentShape(.accessibility, Rectangle())
            .accessibilityLabel("Photo")
    }
}

struct PhotoImageView: View {
    let photoPath: String
    var contentMode: ContentMode = .fill
    @State private var result: (path: String, image: UIImage?)?
    @Environment(\.mugshotImageSizeReporter) private var reportImageSize

    var body: some View {
        Group {
            if let result, result.path == photoPath, let image = result.image {
                SipPhotoContent(image: image, contentMode: contentMode)
            } else {
                SipPhotoStatus(unavailable: result?.path == photoPath)
            }
        }
        .task(id: photoPath) {
            let path = photoPath
            let image = await load(path)
            guard !Task.isCancelled, path == photoPath else { return }
            result = (path, image)
            if let image { reportImageSize?(image.size) }
        }
    }

    private func load(_ path: String) async -> UIImage? {
#if DEBUG
        if path == SavedAuditFixtures.photoKey { return UIImage(named: "V3QuietCafeCorner") }
        if path == SavedAuditFixtures.secondaryPhotoKey { return UIImage(named: "V3CreamyLatte") }
#endif
        return await PhotoCache.shared.image(forKey: path)
    }
}

struct PhotoThumbnailView: View {
    let photoPath: String?
    var size: CGFloat = 60

    var body: some View {
        Rectangle().fill(Color.sandBeige.opacity(0.72))
            .frame(width: size, height: size)
            .overlay {
                if let photoPath {
                    PhotoImageView(photoPath: photoPath)
                        .environment(\.mugshotImageSizeReporter, nil)
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(Color.roastBrown)
                        .accessibilityLabel("No photo")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
    }
}
