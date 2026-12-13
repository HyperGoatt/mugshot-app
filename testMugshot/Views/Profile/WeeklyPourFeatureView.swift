import SwiftUI

struct WeeklyPourPresentation: Identifiable {
    let ownerID: UUID
    var id: UUID { ownerID }
}

struct WeeklyPourInvitation: View {
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Button(action: open) {
            let layout = textSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                VStack(alignment: .leading, spacing: 8) {
                    Text("THE WEEKLY POUR")
                        .font(.caption.weight(.bold)).tracking(1.4)
                    Text("Your week in sips.")
                        .font(.system(.title2, design: .serif))
                        .fixedSize(horizontal: false, vertical: true)
                    Label("Open my week", systemImage: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                MugsyCatalogView(pose: .journalKeeper, rendering: .artwork)
                    .frame(width: 92, height: 104)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(Color.espressoBrown)
            .padding(20)
            .background(Color.mugshotMint.opacity(0.5), in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Week in review. Your Weekly Pour. Open your latest completed week.")
        .accessibilityIdentifier("weeklyPour.invitation")
    }
}

struct WeeklyPourFeatureView: View {
    let ownerID: UUID
    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var homeStore = HomeRecipeWorkspaceStore.shared
    @StateObject private var store: WeeklyPourStore
    @State private var window = WeeklyPourWindow.latestCompleted()
    @State private var retry = 0
    @State private var showsArchive = false

    init(ownerID: UUID, initialWindow: WeeklyPourWindow? = nil) {
        self.ownerID = ownerID
        _store = StateObject(wrappedValue: WeeklyPourStore(ownerID: ownerID))
        _window = State(initialValue: initialWindow ?? .latestCompleted())
    }

    private var ownsPresentation: Bool { authModel.authenticatedUser?.id == ownerID }

    var body: some View {
        Group {
            if ownsPresentation, let story = store.story {
                WeeklyPourStoryView(story: story, onClose: { dismiss() },
                    onChooseWeek: { showsArchive = true },
                    canShare: { ownsPresentation && scenePhase == .active })
                    .id(story.window)
            } else {
                WeeklyPourLoadingView(
                    failure: store.failure,
                    onClose: { dismiss() },
                    onRetry: { retry += 1 },
                    onChoose: { showsArchive = true }
                )
            }
        }
        .background(Color.creamWhite)
        .privacySensitive()
        .task(id: "\(window.end.timeIntervalSince1970)|\(retry)") { await load() }
        .sheet(isPresented: $showsArchive) {
            WeeklyPourArchiveView(selected: window) { selected in window = selected }
                .modifier(MugshotDebugDynamicTypeModifier())
        }
        .onChange(of: authModel.authenticatedUser?.id) { _, account in
            if account != ownerID { store.invalidate(); dismiss() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mugshotSafetyAccessChanged)) { _ in
            store.invalidate()
            retry += 1
        }
        .onDisappear { store.invalidate() }
    }

    @MainActor private func load() async {
        guard ownsPresentation else { store.invalidate(); return }
        let local: [WeeklyPourMoment]
        do {
            let snapshot = try homeStore.exportSnapshot(ownerID: ownerID)
            local = WeeklyPourDataSource.privateMoments(snapshot.attempts, ownerID: ownerID)
        } catch {
            await store.load(window: window, local: []) { _, _ in throw error }
            return
        }
        await store.load(window: window, local: local) { owner, interval in
            let service = VisitService(client: try SupabaseClientProvider.shared.client())
            return try await service.fetchWeeklyPour(userID: owner, window: interval)
                .map(WeeklyPourDataSource.moment)
        }
        if ownsPresentation, store.story != nil {
            await MugsyReminderCoordinator.shared.recordWeekViewed(window.end)
        }
        if !ownsPresentation { store.invalidate() }
    }
}

struct WeeklyPourLoadingView: View {
    let failure: String?
    let onClose: () -> Void
    let onRetry: () -> Void
    let onChoose: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Weekly Pour").font(.headline)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Close")
            }
            if let failure {
                ScrollView {
                    VStack(spacing: 16) {
                        Image(systemName: "wifi.exclamationmark").font(.title).accessibilityHidden(true)
                        Text("A moment to reconnect.")
                            .font(.system(.title2, design: .serif))
                            .accessibilityAddTraits(.isHeader)
                        Text(failure).font(.body).foregroundStyle(Color.roastBrown)
                        Button("Try again", action: onRetry)
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("weeklyPour.retry")
                        Button("Choose another week", action: onChoose)
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                }
            } else {
                ProgressView("Gathering your week…")
                    .tint(.mugshotSageText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: 500)
        .padding(.horizontal, 20)
        .foregroundStyle(Color.espressoBrown)
        .frame(maxWidth: .infinity)
    }
}

struct WeeklyPourArchiveView: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let selected: WeeklyPourWindow
    let onSelect: (WeeklyPourWindow) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var chosenDate = Date()
    private let latest = WeeklyPourWindow.latestCompleted()

    var body: some View {
        NavigationStack {
            List {
                Section("Your completed weeks") {
                    ForEach(0..<12, id: \.self) { index in
                        let week = WeeklyPourWindow(endingAt: latest.end.addingTimeInterval(-Double(index) * WeeklyPourWindow.duration))
                        Button { choose(week) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(week.title).foregroundStyle(Color.espressoBrown)
                                    Text(week.yearLabel).font(.caption).foregroundStyle(Color.roastBrown)
                                }
                                Spacer()
                                if week == selected {
                                    Image(systemName: "checkmark").foregroundStyle(Color.mugshotSageText)
                                }
                            }.frame(minHeight: 44)
                        }
                        .accessibilityLabel("\(week.title), \(week.yearLabel)\(week == selected ? ", selected" : "")")
                    }
                }
                Section("A little further back") {
                    if textSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Choose a date").accessibilityHidden(true)
                            datePicker.labelsHidden()
                        }
                    } else {
                        datePicker
                    }
                    Button("Open that week") {
                        let dayEnd = Calendar.current.startOfDay(for: chosenDate).addingTimeInterval(86399)
                        choose(.latestCompleted(at: min(dayEnd, latest.end)))
                    }.foregroundStyle(Color.mugshotSageText)
                }
            }
            .scrollContentBackground(.hidden).background(Color.creamWhite)
            .navigationTitle("Your Weekly Pours").navigationBarTitleDisplayMode(.inline)
            .toolbar { MugshotToolbarAction(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.light)
        .onAppear { chosenDate = min(selected.end, latest.end) }
    }

    private var datePicker: some View {
        DatePicker("Choose a date", selection: $chosenDate, in: ...latest.end, displayedComponents: .date)
    }

    private func choose(_ week: WeeklyPourWindow) { onSelect(week); dismiss() }
}
