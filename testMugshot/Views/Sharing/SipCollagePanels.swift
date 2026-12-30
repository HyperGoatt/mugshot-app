import SwiftUI

struct CollagePanel<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(title).font(.system(size: 28, design: .serif))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.subheadline.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .background(.white, in: Circle())
                }
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 17)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 3)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.top, 24)
        .buttonStyle(.plain)
    }
}

struct CollageApply: View {
    let title: String
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.mugshotMint, in: Capsule())
                .opacity(enabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.creamWhite)
    }
}

struct SipCollagePhotos: View {
    @Binding var draft: SipCollageDraft
    @State private var picks: [Int]
    @Environment(\.dismiss) private var dismiss

    init(draft: Binding<SipCollageDraft>) {
        _draft = draft
        _picks = State(initialValue: draft.wrappedValue.selected)
    }

    private var count: Int { draft.source.photos.count }

    var body: some View {
        CollagePanel("Choose photos") {
            Text("Tap photos in the order you want. The first one leads your collage.")
                .font(.subheadline).foregroundStyle(Color.roastBrown)
            HStack(spacing: 16) {
                Text("\(picks.count) of \(count) selected")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.espressoBrown)
                Spacer()
                Button("Select all") { picks = Array(draft.source.photos.indices) }
                Button("Clear") { picks = [] }
            }
            .foregroundStyle(Color.mugshotSageText)
            .font(.subheadline.weight(.medium))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: count > 6 ? 4 : 3), spacing: 10) {
                ForEach(draft.source.photos.indices, id: \.self) { index in
                    photo(index)
                }
            }
            .padding(.horizontal, 3)
        }
        .safeAreaInset(edge: .bottom) {
            CollageApply(title: picks.isEmpty ? "Choose a photo" : picks.count == 1 ? "Use 1 photo" : "Use \(picks.count) photos",
                         enabled: !picks.isEmpty) {
                draft.select(picks)
                dismiss()
            }
        }
        .presentationDetents([.height(count > 6 ? 610 : 575), .large])
    }

    private func photo(_ index: Int) -> some View {
        let order = picks.firstIndex(of: index)
        let shape = RoundedRectangle(cornerRadius: 14)
        return Button {
            if let order { picks.remove(at: order) } else { picks.append(index) }
        } label: {
            Color.sandBeige.aspectRatio(0.75, contentMode: .fit)
                .overlay {
                    Image(uiImage: draft.source.photos[index]).resizable().scaledToFill()
                }
                .clipShape(shape)
                .overlay(alignment: .topTrailing) {
                    Text(order.map { "\($0 + 1)" } ?? "")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(order == nil ? Color.white : Color.mugshotSageText, in: Circle())
                        .overlay { Circle().stroke(Color.white, lineWidth: 1) }
                        .padding(6)
                }
                .overlay(alignment: .bottomLeading) {
                    if order == 0 {
                        Text("Cover").font(.caption2.weight(.medium)).foregroundStyle(.white)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Color.espressoBrown.opacity(0.7), in: Capsule())
                            .padding(6)
                    }
                }
                .overlay {
                    if order != nil { shape.inset(by: -2).stroke(Color.mugshotSageText, lineWidth: 1) }
                }
        }
        .accessibilityLabel("Photo \(index + 1)")
        .accessibilityValue(order.map { $0 == 0 ? "Cover" : "Selected, \($0 + 1)" } ?? "Not selected")
        .accessibilityIdentifier("collage.photo.\(index)")
    }
}

struct SipCollageDetails: View {
    @Binding var draft: SipCollageDraft
    let chooseSips: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        CollagePanel("Image details") {
            VStack(spacing: 0) {
                if draft.sources.contains(where: { !$0.cafe.isEmpty }) {
                    Toggle(isOn: $draft.showCafe) {
                        Label(draft.source.cafe == "At home" ? "Place" : "Cafe", systemImage: "storefront")
                    }
                    .frame(minHeight: 55)
                    Divider()
                }
                Toggle(isOn: $draft.ratings) { Label("Ratings", systemImage: "star.fill") }
                    .frame(minHeight: 55)
                if !draft.grouped, !draft.selected.isEmpty {
                    Divider()
                    Toggle(isOn: $draft.sticker) { Label("Mugsy sticker", systemImage: "sparkles") }
                        .frame(minHeight: 55)
                }
            }
            .font(.body.weight(.medium))
            .padding(.horizontal, 16)
            .background(.white, in: RoundedRectangle(cornerRadius: 19))
            Text("Your caption, tags and journal notes stay out of the image.")
                .font(.subheadline).foregroundStyle(Color.roastBrown)
            if !draft.selected.isEmpty {
                Button(action: chooseSips) {
                    HStack {
                        Image(systemName: "plus").foregroundStyle(Color.mugshotSageText)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(draft.grouped ? "Choose sips" : "Add other sips").font(.headline)
                            Text("One cover per post in a separate Story layout")
                                .font(.footnote).foregroundStyle(Color.roastBrown)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .padding(15)
                    .background(.white, in: RoundedRectangle(cornerRadius: 19))
                }
            }
        }
        .safeAreaInset(edge: .bottom) { CollageApply(title: "Done") { dismiss() } }
        .presentationDetents([.height(500), .large])
    }
}

struct SipCollageSizePicker: View {
    @Binding var draft: SipCollageDraft
    @Environment(\.dismiss) private var dismiss
    @State private var previews: [SipCollageFormat: UIImage] = [:]

    var body: some View {
        CollagePanel("Image size") {
            HStack(spacing: 10) {
                ForEach(SipCollageFormat.allCases) { format in
                    Button {
                        draft.format = format
                        dismiss()
                    } label: {
                        VStack(spacing: 6) {
                            Color.clear.frame(height: 246).overlay {
                                if let image = previews[format] {
                                    Image(uiImage: image).resizable().scaledToFit()
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                        .shadow(color: Color.espressoBrown.opacity(0.12), radius: 6)
                                } else { ProgressView() }
                            }
                            Text(format == .story ? "Story · 9:16" : "Feed post · 4:5").font(.subheadline.bold())
                            Text(format == .story ? "1080 × 1920" : "1080 × 1350")
                                .font(.caption).foregroundStyle(Color.roastBrown)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 18))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(draft.format == format ? Color.mugshotSageText : Color.clear, lineWidth: 2)
                        }
                    }
                    .accessibilityAddTraits(draft.format == format ? .isSelected : [])
                }
            }
            Text("Both sizes use every photo you selected.")
                .font(.subheadline).foregroundStyle(Color.roastBrown)
        }
        .presentationDetents([.height(470), .large])
        .task {
            for format in SipCollageFormat.allCases {
                var sample = draft
                sample.format = format
                let image = await Task.detached(priority: .userInitiated) { [sample] in sample.artwork(width: 432) }.value
                guard !Task.isCancelled else { return }
                previews[format] = image
            }
        }
    }
}

struct SipCollageAdjustment: View {
    @Binding var draft: SipCollageDraft
    let index: Int
    let frame: CGRect
    @State private var crop: SipCollageCrop
    @State private var start: SipCollageCrop?
    @Environment(\.dismiss) private var dismiss

    init(draft: Binding<SipCollageDraft>, index: Int, frame: CGRect) {
        _draft = draft
        self.index = index
        self.frame = frame
        let value = draft.wrappedValue
        _crop = State(initialValue: value.crops[value.selected[index]] ?? .init())
    }

    var body: some View {
        CollagePanel("Photo \(index + 1) of \(draft.selected.count)") {
            if draft.selected.indices.contains(index) {
                let id = draft.selected[index]
                cropView(draft.source.photos[id])
                HStack {
                    Image(systemName: "magnifyingglass")
                    Slider(value: $crop.zoom, in: 1...3)
                        .accessibilityLabel("Zoom")
                    Button("Reset") { crop = .init() }
                }
                .foregroundStyle(Color.mugshotSageText)
                HStack {
                    if index == 0 {
                        Label("Cover photo", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    } else {
                        Button {
                            draft.crops[id] = crop
                            draft.select([id] + draft.selected.filter { $0 != id })
                            dismiss()
                        } label: {
                            Label("Make cover", systemImage: "star")
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(.white, in: Capsule())
                        }
                    }
                    if draft.selected.count > 1 {
                        Button {
                            draft.select(draft.selected.filter { $0 != id })
                            dismiss()
                        } label: {
                            Label("Leave out", systemImage: "xmark")
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(.white, in: Capsule())
                        }
                    }
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                Text("Drag to reframe. This changes the shared image only.")
                    .font(.subheadline).foregroundStyle(Color.roastBrown)
            }
        }
        .safeAreaInset(edge: .bottom) {
            CollageApply(title: "Apply") {
                if draft.selected.indices.contains(index) { draft.crops[draft.selected[index]] = crop }
                dismiss()
            }
        }
        .presentationDetents([.height(660), .large])
    }

    private func cropView(_ image: UIImage) -> some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / frame.width, proxy.size.height / frame.height)
            let box = CGRect(origin: .zero, size: CGSize(width: frame.width * scale, height: frame.height * scale))
            let imageRect = crop.imageRect(size: image.size, in: box)
            Image(uiImage: image)
                .resizable()
                .frame(width: imageRect.width, height: imageRect.height)
                .offset(x: imageRect.minX, y: imageRect.minY)
                .frame(width: box.width, height: box.height, alignment: .topLeading)
                .clipped()
                .contentShape(Rectangle())
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                .highPriorityGesture(DragGesture(minimumDistance: 1).onChanged { value in
                    let origin = start ?? crop
                    start = origin
                    let extraX = imageRect.width - box.width
                    let extraY = imageRect.height - box.height
                    if extraX > 0.1 { crop.x = min(1, max(0, origin.x - value.translation.width / extraX)) }
                    if extraY > 0.1 { crop.y = min(1, max(0, origin.y - value.translation.height / extraY)) }
                }.onEnded { _ in start = nil })
        }
        .frame(height: 338)
        .background(Color.sandBeige, in: RoundedRectangle(cornerRadius: 18))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}
