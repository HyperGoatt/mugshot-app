import SwiftUI

struct WeeklyPourStoryView: View {
    let story: WeeklyPourStory
    let onClose: () -> Void
    let onChooseWeek: () -> Void
    let canShare: () -> Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("MugshotSettings.haptics.v1") private var haptics = true
    @State private var chapterIndex = 0
    @State private var showsShare = false
    @State private var flipped = false
    @State private var photoNeedsRetry = false
    @State private var revealed = false
    @State private var visited = Set<WeeklyPourChapter>()
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 42
    private var chapter: WeeklyPourChapter { story.chapters[min(chapterIndex, story.chapters.count - 1)] }
    private var dark: Bool { chapter == .standout }
    private var reduced: Bool { reduceMotionOverride ?? reduceMotion }
    private var ink: Color { dark ? .creamWhite : .espressoBrown }
    private var supportingInk: Color { dark ? .creamWhite : .roastBrown }
    private var canvas: Color { dark ? .darkRoast : chapter == .repeatOrder ? .mugshotMint : .creamWhite }
    private var quiet: Bool { story.moments.isEmpty }

    var body: some View {
        GeometryReader { geometry in
            pages(size: geometry.size)
        }
        .foregroundStyle(ink).background(canvas.ignoresSafeArea())
        .preferredColorScheme(dark ? .dark : .light)
        .sheet(isPresented: $showsShare) {
            WeeklyPourSharePreview(story: story, canShare: canShare)
                .modifier(MugshotDebugDynamicTypeModifier())
        }
        .task(id: chapter) {
            let shouldAnimate = !visited.contains(chapter) && !reduced && scenePhase == .active
            visited.insert(chapter)
            revealed = !shouldAnimate
            if shouldAnimate {
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(MugshotMotion.settle) { revealed = true }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { revealed = true; showsShare = false }
        }
        .onChange(of: reduced) { _, value in if value { revealed = true } }
    }

    private func pages(size: CGSize) -> some View {
        let compact = size.height < 730
        let artScale = max(0, min((size.width - 24) / 365, compact ? (quiet ? 0.64 : 0.76) : 1))
        return VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: compact ? 14 : 20) {
                        chapterContent(artScale: artScale, width: size.width - 40, compact: compact)
                    }
                    .frame(maxWidth: 500)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, compact ? 12 : 24)
                    .padding(.bottom, 24)
                    .id(chapter)
                }
                .onChange(of: chapterIndex) { _, _ in proxy.scrollTo(chapter, anchor: .top) }
            }
            .accessibilityIdentifier("weeklyPour.content")
            .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                if value.translation.width < -55 { next() }
                else if value.translation.width > 55 { select(chapterIndex - 1) }
            })
            footer
        }
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button(action: onChooseWeek) {
                    HStack(spacing: 7) {
                        if textSize.isAccessibilitySize {
                            Text("Weeks").font(.caption.weight(.semibold))
                        } else {
                            Text("THE WEEKLY POUR").font(.caption.weight(.bold)).tracking(1.6)
                        }
                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Choose a week. Currently \(story.window.title)")
                .accessibilityIdentifier("weeklyPour.archive")
                Spacer(minLength: 0)
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.body.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(width: 44, height: 44).background(ink.opacity(0.07), in: Circle())
                }
                .accessibilityLabel("Close Week in review").accessibilityIdentifier("weeklyPour.close")
            }.buttonStyle(.plain)
            HStack(spacing: 5) {
                ForEach(Array(story.chapters.enumerated()), id: \.element) { index, _ in
                    Capsule().fill(ink.opacity(index <= chapterIndex ? 0.85 : 0.15)).frame(height: 3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Chapter \(chapterIndex + 1) of \(story.chapters.count)")
            .accessibilityValue(chapter.rawValue)
            .accessibilityIdentifier("weeklyPour.progress")
        }
        .frame(maxWidth: 500)
        .padding(.horizontal, 20).padding(.top, 6)
    }

    @ViewBuilder private func chapterContent(artScale: CGFloat, width: CGFloat, compact: Bool) -> some View {
        switch chapter {
        case .cover: cover(scale: artScale)
        case .moments: moments
        case .standout: if let standout = story.standout { highlight(standout, compact: compact) }
        case .places: places
        case .repeatOrder: if let repeated = story.repeatedDrink { repeatOrder(repeated) }
        case .keepsake: keepsake(width: width)
        }
    }

    private func cover(scale: CGFloat) -> some View {
        Group {
            eyebrow("\(story.window.title), \(story.window.yearLabel)")
            headline(quiet ? "A quiet week.\nStill your story." : story.moments.count == 1
                     ? "One sip.\nA whole moment." : "Your week,\nfreshly brewed.")
            ZStack {
                Ellipse().fill(Color.mugshotMint.opacity(0.45)).frame(width: 264, height: 220).offset(y: 30)
                if !quiet, let first = story.photos.first {
                    polaroid(first, width: 123, height: 156)
                        .rotationEffect(.degrees(revealed ? -13 : -3))
                        .offset(x: revealed ? -90 : -24, y: 25)
                }
                if story.photos.count > 1, let last = story.photos.last {
                    polaroid(last, width: 123, height: 156)
                        .rotationEffect(.degrees(revealed ? 12 : 3))
                        .offset(x: revealed ? 92 : 24, y: 43)
                }
                mugsy(quiet ? .cozyRitual : .welcomeWave, size: 228)
                    .offset(y: revealed ? -7 : 3)
            }
            .frame(width: 340, height: 275)
            .scaleEffect(scale)
            .frame(width: 340 * scale, height: 275 * scale)
            note(quiet ? "Nothing to recap this time.\nThere’s room here for every pace."
                 : story.moments.count == 1 ? "A little moment you kept.\nLet’s give it another sip."
                 : "\(story.moments.count) little moments.\nLet’s give them another sip.")
            Label(quiet ? "No catching up needed." : "A little story, just for you.",
                  systemImage: quiet ? "leaf" : "lock.fill")
                .font(.caption).foregroundStyle(Color.mugshotSageText)
                .fixedSize(horizontal: false, vertical: true)
            if quiet {
                Button(action: onChooseWeek) {
                    Text("Browse my earlier weeks")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(Color.mugshotSageText)
            }
        }
    }

    private var moments: some View {
        Group {
            eyebrow("The moments you kept")
            headline("A little coffee.\nA lot of life.")
            Text("\(story.moments.count) moments remembered")
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.mugshotSageText)
            ZStack {
                if let first = story.photos.first {
                    polaroid(first, width: 142, height: 174).rotationEffect(.degrees(-9)).offset(x: -68, y: -9)
                }
                if story.photos.count > 1, let last = story.photos.last {
                    polaroid(last, width: 147, height: 178).rotationEffect(.degrees(8)).offset(x: 69, y: 3)
                }
                mugsy(.journalKeeper, size: story.photos.isEmpty ? 210 : 134)
                    .offset(y: story.photos.isEmpty ? 0 : 26)
            }.frame(height: 205)
            VStack(spacing: 0) {
                ForEach(story.moments) { moment in
                    let stacked = textSize >= .xxLarge
                    let layout = stacked
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                    layout {
                        Text(moment.date.formatted(.dateTime.weekday(stacked ? .wide : .abbreviated).day()))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.mugshotSageText)
                            .frame(minWidth: stacked ? 0 : 64, alignment: .leading)
                            .fixedSize(horizontal: !stacked, vertical: true)
                        Text(moment.drink)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if moment.isAtHome {
                            Label("At home", systemImage: "house")
                                .labelStyle(.iconOnly)
                                .font(.subheadline)
                                .foregroundStyle(Color.roastBrown)
                        }
                    }
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                    if moment.id != story.moments.last?.id { Divider().overlay(Color.mugshotLine) }
                }
            }
        }
    }

    private func highlight(_ moment: WeeklyPourMoment, compact: Bool) -> some View {
        Group {
            eyebrow(story.hasRatedStandout ? "Your highest-rated sip" : "A moment to come back to")
            headline(story.hasRatedStandout ? "That one\nreally good sip." : "The little things\nstay with you.")
            WeeklyPourTurningMemory(
                moment: moment, ownerID: story.ownerID, flipped: flipped,
                reduced: reduced, height: compact ? 216 : 270,
                photoNeedsRetry: $photoNeedsRetry, turn: turnMemory
            )
            VStack(alignment: .leading, spacing: 7) {
                let stacked = textSize >= .xxLarge
                let layout = stacked
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                layout {
                    Text(moment.drink)
                        .font(.system(.title2, design: .serif))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let rating = moment.recordedRating {
                        Label(rating.formatted(.number.precision(.fractionLength(1))), systemImage: "star.fill")
                            .font(.subheadline.weight(.medium))
                            .fixedSize()
                            .accessibilityLabel("\(rating.formatted()) out of 5")
                    }
                }
                Text("\(moment.location) · \(moment.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))")
                    .font(.subheadline)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if moment.caption != nil {
                if photoNeedsRetry && !flipped {
                    Button(action: turnMemory) {
                        Label("Read saved caption", systemImage: "quote.opening")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(Color.mugshotMint)
                    .accessibilityIdentifier("weeklyPour.turnMemory")
                } else {
                    Label(flipped ? "Tap to turn the memory back." : "Tap the memory to read your caption.",
                          systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption).foregroundStyle(Color.mugshotMint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func turnMemory() {
        guard story.standout?.caption != nil else { return }
        withAnimation(reduced ? nil : MugshotMotion.reveal) { flipped.toggle() }
        MugshotHaptic.selection.play(isEnabled: haptics)
    }

    private var places: some View {
        Group {
            eyebrow("Out & about. Or right at home.")
            headline(story.places.isEmpty ? "Some good ones\nstay at home." : "Your little\ncoffee circuit.")
            let layout = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(spacing: 14))
            ForEach(story.places) { place in
                layout {
                    if let moment = place.moments.first {
                        WeeklyPourPhotoView(moment: moment, ownerID: story.ownerID)
                            .frame(width: textSize.isAccessibilitySize ? 140 : 90,
                                   height: textSize.isAccessibilitySize ? 140 : 96)
                            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Text(place.name).font(.system(.title3, design: .serif))
                        Label("\(place.count) \(place.count == 1 ? "sip" : "sips")", systemImage: "mappin")
                            .font(.subheadline).foregroundStyle(Color.mugshotSageText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
                Divider()
            }
            if story.homeCount > 0 {
                layout {
                    mugsy(.cozyRitual, size: 92)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(story.homeCount) at-home \(story.homeCount == 1 ? "sip" : "sips").")
                            .font(.system(.title3, design: .serif))
                        Text("Your own little ritual.").font(.subheadline).foregroundStyle(Color.roastBrown)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func repeatOrder(_ repeated: WeeklyPourRepeatedDrink) -> some View {
        Group {
            eyebrow("The repeat order")
            headline("The usual?\n\(repeated.name).")
            ZStack {
                Text("\(repeated.moments.count)")
                    .font(.system(size: 180, weight: .regular, design: .serif))
                    .foregroundStyle(Color.mugshotSageText.opacity(0.22)).offset(x: -82, y: -20)
                    .accessibilityHidden(true)
                if let first = repeated.moments.first {
                    polaroid(first, width: 185, height: 212).rotationEffect(.degrees(-8)).offset(x: 22, y: -12)
                }
                mugsy(.firstSipCelebration, size: 122).offset(x: -94, y: 76)
            }.frame(height: 270)
            let layout = textSize >= .xxLarge
                ? AnyLayout(VStackLayout(spacing: 8))
                : AnyLayout(HStackLayout(spacing: 14))
            layout {
                ForEach(repeated.moments.prefix(4)) { moment in
                    Text(moment.date.formatted(.dateTime.weekday(.abbreviated).day()))
                        .font(.subheadline.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            note("You came back to it \(repeated.moments.count == 2 ? "twice" : "\(repeated.moments.count) times").\nSome things just become your thing.")
        }
    }

    private func keepsake(width: CGFloat) -> some View {
        Group {
            eyebrow("That was your Weekly Pour")
            headline("A week\nworth keeping.")
            WeeklyPourCardPreview(summary: story.shareSummary(includePrivate: true), width: width)
                .rotationEffect(.degrees(reduced ? 0 : -2)).padding(.vertical, 8)
            Text("Only you see this recap. You can choose which counts go on a separate share card.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if canShare() { showsShare = true }
            } label: {
                Label("Make a share card", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("weeklyPour.sharePreview")
        }
    }

    private var footer: some View {
        let last = quiet || chapter == .keepsake
        return HStack(spacing: 12) {
            if chapterIndex > 0 {
                Button { select(chapterIndex - 1) } label: {
                    Image(systemName: "arrow.left").font(.body.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(width: 52, height: 52).background(ink.opacity(0.07), in: Circle())
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Previous chapter")
                .accessibilityIdentifier("weeklyPour.previous")
            }
            Button(action: next) {
                HStack(spacing: 10) {
                    ViewThatFits(in: .horizontal) {
                        Text(last ? "Back to my journal" : chapter == .cover ? "Let’s rewind" : "Next")
                            .fixedSize()
                        Text(last ? "Journal" : "Next")
                    }
                    if !last {
                        Image(systemName: "arrow.right").dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                }
                .font(.body.weight(.semibold))
                .contentTransition(.identity)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(dark ? Color.espressoBrown : .foamWhite)
                .background(dark ? Color.mugshotMint : .espressoBrown, in: Capsule())
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("weeklyPour.next")
            .transaction(value: chapter) { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 500)
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(canvas)
    }

    private func select(_ index: Int) {
        guard story.chapters.indices.contains(index), index != chapterIndex else { return }
        // A button's release must not crossfade chapter labels or mix
        // light and dark text. The cover owns its own reveal.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            flipped = false
            photoNeedsRetry = false
            chapterIndex = index
        }
        MugshotHaptic.selection.play(isEnabled: haptics)
    }
    private func next() {
        if chapterIndex == story.chapters.count - 1 { onClose() }
        else { select(chapterIndex + 1) }
    }
    private func eyebrow(_ text: String) -> some View {
        Text(text.uppercased()).font(.caption2.weight(.bold)).tracking(1.6)
            .foregroundStyle(dark ? Color.mugshotMint : .mugshotSageText)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
    private func headline(_ text: String) -> some View {
        Text(textSize.isAccessibilitySize ? text.replacingOccurrences(of: "\n", with: " ") : text)
            .font(textSize.isAccessibilitySize ? .system(.title2, design: .serif) : .system(size: titleSize, design: .serif))
            .tracking(-0.8)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.body).lineSpacing(3).multilineTextAlignment(.center)
            .foregroundStyle(supportingInk).fixedSize(horizontal: false, vertical: true)
    }
    private func mugsy(_ pose: MugsyCatalogPose, size: CGFloat) -> some View {
        MugsyCatalogView(pose: pose, rendering: .artwork).frame(width: size, height: size).accessibilityHidden(true)
    }
    private func polaroid(_ moment: WeeklyPourMoment, width: CGFloat, height: CGFloat) -> some View {
        WeeklyPourPhotoView(moment: moment, ownerID: story.ownerID, decorative: true)
            .frame(width: width - 14, height: height - 25).clipped()
            .padding(.horizontal, 7).padding(.top, 7).padding(.bottom, 18)
            .background(Color.foamWhite)
            .shadow(color: .espressoBrown.opacity(0.1), radius: 9, x: 0, y: 5)
    }
}

/// Keep the photo mounted through a turn so the authorized media task does
/// not restart. Its Retry button is a sibling of the caption control.
private struct WeeklyPourTurningMemory: View {
    let moment: WeeklyPourMoment
    let ownerID: UUID
    let flipped: Bool
    let reduced: Bool
    let height: CGFloat
    @Binding var photoNeedsRetry: Bool
    let turn: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            if photoNeedsRetry && !flipped {
                Color.sandBeige.frame(height: height)
            } else {
                Button(action: turn) {
                    Group {
                        if flipped {
                            caption
                        } else {
                            Color.clear
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: height)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(moment.caption == nil)
                .accessibilityLabel(flipped ? "Saved caption: \(moment.caption ?? ""). Return to memory."
                                    : "\(moment.drink)\(moment.caption == nil ? "" : ". Read saved caption.")")
                .accessibilityIdentifier("weeklyPour.turnMemory")
            }
            WeeklyPourPhotoView(moment: moment, ownerID: ownerID, onRetryVisibilityChange: { photoNeedsRetry = $0 })
                .frame(height: height)
                .opacity(flipped ? 0 : 1)
                .accessibilityHidden(flipped)
                .allowsHitTesting(!flipped)
        }
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.heroCard))
        .rotation3DEffect(.degrees(reduced || !flipped ? 0 : 180), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
    }

    private var caption: some View {
        VStack(spacing: 16) {
            Image(systemName: "quote.opening").font(.title).foregroundStyle(Color.mugshotSageText)
            Text(moment.caption ?? "")
                .font(.system(.title2, design: .serif))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("Your saved caption").font(.caption.weight(.semibold)).foregroundStyle(Color.roastBrown)
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: height)
        .background(Color.sandBeige)
        .foregroundStyle(Color.espressoBrown)
        .rotation3DEffect(.degrees(reduced ? 0 : 180), axis: (x: 0, y: 1, z: 0))
    }
}
