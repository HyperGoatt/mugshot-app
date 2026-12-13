import SwiftUI

struct ReactionPeopleView: View {
    let visitID: UUID
    let dataManager: DataManager
    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var chosenSize: PresentationDetent?
    @State private var filter: PostReactionKind?
    @State private var people: [ReactionPeoplePage.Person] = []
    @State private var counts: VisitReactionState?
    @State private var cursor: ReactionPeoplePage.Cursor?
    @State private var loading = true
    @State private var error: String?
    @State private var requestID = UUID()
    @State private var profile: PeopleProfileRoute?

    var body: some View {
        NavigationStack {
            List {
                if let counts {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: DesignSystem.Space.md) {
                                filterButton(nil, title: "All \(counts.totalCount)")
                                ForEach(PostReactionKind.allCases) { kind in
                                    if counts.count(for: kind) > 0 || filter == kind {
                                        filterButton(kind, title: "\(kind.title) \(counts.count(for: kind))")
                                    }
                                }
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                }
                ForEach(people) { person in
                    Button {
                        profile = PeopleProfileRoute(id: person.user_id, displayName: person.display_name,
                            username: person.username, state: person.user_id == authModel.authenticatedUser?.id ? .self : .none)
                    } label: {
                        HStack(spacing: DesignSystem.Space.sm) {
                            if !textSize.isAccessibilitySize {
                                MugshotAvatar(name: person.display_name, size: 44, imageURL: person.avatar_url)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(person.display_name).font(.headline)
                                Text("@\(person.username)").font(.subheadline).foregroundStyle(Color.roastBrown)
                                if textSize.isAccessibilitySize {
                                    Text(person.reaction_kind.title).font(.footnote.weight(.semibold))
                                        .foregroundStyle(Color.mugshotSageText)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if !textSize.isAccessibilitySize {
                                Image(systemName: person.reaction_kind.systemImage)
                                    .foregroundStyle(Color.mugshotSageText)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(person.display_name), @\(person.username), \(person.reaction_kind.title)")
                }
                if let error {
                    Text(error).foregroundStyle(Color.roastBrown)
                    Button(people.isEmpty ? "Try again" : "Reload from the start") {
                        Task { await load(more: false) }
                    }
                    .frame(minHeight: 44)
                } else if !loading && people.isEmpty {
                    Text("No reactions yet.").foregroundStyle(Color.roastBrown)
                }
                if loading { ProgressView("Loading reactions…") }
                if cursor != nil && !loading {
                    Button("Load more") { Task { await load(more: true) } }
                        .frame(minHeight: 44)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.creamWhite)
            .tint(.mugshotSageText)
            .navigationTitle("Reactions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { MugshotToolbarAction(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .navigationDestination(item: $profile) { route in
                PublicProfileView(route: route, dataManager: dataManager, onRelationshipChanged: { await load(more: false) })
            }
            .task(id: filter) { await load(more: false) }
            .refreshable { await load(more: false) }
            .onChange(of: authModel.authenticatedUser?.id) { _, _ in dismiss() }
        }
        .presentationDetents([.medium, .large], selection: Binding(
            get: { chosenSize ?? (textSize.isAccessibilitySize ? .large : .medium) },
            set: { chosenSize = $0 }
        ))
        .presentationDragIndicator(.visible)
    }

    private func filterButton(_ kind: PostReactionKind?, title: String) -> some View {
        Button { filter = kind } label: {
            HStack {
                if let kind { Image(systemName: kind.systemImage).accessibilityHidden(true) }
                Text(title).font(.subheadline.weight(filter == kind ? .bold : .regular))
            }
            .foregroundStyle(filter == kind ? Color.mugshotSageText : Color.roastBrown)
            .frame(minWidth: 48, minHeight: 48)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(filter == kind ? .isSelected : [])
    }

    @MainActor private func load(more: Bool) async {
        let token = UUID(); requestID = token; loading = true; error = nil
        if !more { people = []; cursor = nil }
        defer { if requestID == token { loading = false } }
        do {
            let page = try await ReactionPeopleService().page(visitID: visitID, kind: filter, cursor: more ? cursor : nil)
            guard token == requestID else { return }
            let existing = Set(people.map(\.id))
            people += page.people.filter { !existing.contains($0.id) }
            counts = page.counts; cursor = page.next_cursor
        } catch {
            guard !Task.isCancelled, token == requestID else { return }
            self.error = more
                ? "Couldn’t load more reactions. The people already here are still visible."
                : "Couldn’t load reactions. Please try again."
        }
    }
}
