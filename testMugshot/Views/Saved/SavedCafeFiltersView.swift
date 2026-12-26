import SwiftUI

private extension SavedCafeFilter {
    var title: String {
        switch self {
        case .city(let city): city ?? "No city"
        case .visited: "Visited"
        case .unvisited: "Not yet visited"
        case .multipleVisits: "2+ sips"
        case .fourPlus: "4.0+"
        case .fourAndHalfPlus: "4.5+"
        case .unrated: "Unrated"
        case .favorite: "Favorites"
        case .wantToTry: "Want to Try"
        case .imported: "Imported"
        case .hasNote: "Has a note"
        }
    }

    var symbol: String? {
        switch self {
        case .favorite: "heart"
        case .wantToTry: "bookmark"
        case .imported: "square.and.arrow.down"
        case .hasNote: "note.text"
        case .fourPlus, .fourAndHalfPlus: "star.fill"
        default: nil
        }
    }

    var spokenTitle: String {
        switch self {
        case .fourPlus: "Your score, 4 or higher"
        case .fourAndHalfPlus: "Your score, 4.5 or higher"
        case .multipleVisits: "Two or more sips"
        default: title
        }
    }
}

struct SavedCafeFilterButton: View {
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease")
                Text("Filters")
                if count > 0 {
                    Text(count, format: .number)
                        .font(.footnote.bold().monospacedDigit())
                        .foregroundStyle(Color.mugshotSageText)
                        .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 22)
                        .background(Color.foamWhite, in: Capsule())
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(count == 0 ? Color.mugshotSageText : Color.foamWhite)
            .padding(.horizontal, 13)
            .frame(minHeight: 48)
            .background(count == 0 ? Color.foamWhite : Color.mugshotSageText,
                        in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
            .overlay(RoundedRectangle(cornerRadius: DesignSystem.Radius.control)
                .stroke(count == 0 ? Color.mugshotLine : Color.clear))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filter cafes")
        .accessibilityValue(count == 0 ? "No filters applied" : "\(count) applied")
        .accessibilityIdentifier("saved.filters")
    }
}

struct SavedCafeAppliedFilters: View {
    let filters: SavedCafeFilters
    let resultCount: Int
    let change: (SavedCafeFilters) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(MugshotCount.cafes(resultCount))
                    .foregroundStyle(Color.roastBrown)
                Spacer()
                if filters.selected.count > 1 {
                    Button("Clear all") { change(.init()) }
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Clear all filters")
                        .accessibilityIdentifier("saved.filters.clear")
                }
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 38)
            TastingLensFlowLayout(spacing: 6) {
                ForEach(filters.selected.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending },
                        id: \.self) { option in
                    Button {
                        var next = filters
                        next.toggle(option)
                        change(next)
                    } label: {
                        HStack(spacing: 8) {
                            if let symbol = option.symbol { Image(systemName: symbol) }
                            Text(option.title).multilineTextAlignment(.leading)
                            Image(systemName: "xmark").font(.caption.bold())
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.espressoBrown)
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .background(Color.mugshotMint.opacity(0.4), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(option.spokenTitle)")
                    .accessibilityIdentifier("saved.filters.remove.\(option.title)")
                }
            }
        }
    }
}

struct SavedCafeFiltersView: View {
    let query: SavedCafeLibraryQuery
    let entries: [SavedCafeEntry]
    let apply: (SavedCafeFilters) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var heightClass
    @State private var draft: SavedCafeFilters
    @State private var showingCities = false
    @State private var citySearch = ""

    init(query: SavedCafeLibraryQuery, entries: [SavedCafeEntry], apply: @escaping (SavedCafeFilters) -> Void) {
        self.query = query
        self.entries = entries
        self.apply = apply
        _draft = State(initialValue: query.filters)
    }

    var body: some View {
        let count = draft.count(in: entries)
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if typeSize.isAccessibilitySize {
                        Text(query.category.rawValue).font(.headline).accessibilityAddTraits(.isHeader)
                    }
                    if !query.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Label("Matching “\(query.searchText)”", systemImage: "magnifyingglass")
                            .font(.subheadline).foregroundStyle(Color.roastBrown)
                    }
                    cities
                    group("Your visits", visits)
                    group("Your score", scores)
                    group("Saved details", details)
                    if groupCount == 0 {
                        Text(entries.count == 1 ? "One cafe here. More filters appear as you save places." :
                             "These cafes share the same details. Try a different category or search by name.")
                            .foregroundStyle(Color.roastBrown)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            footer(count: count)
        }
        .background(Color.creamWhite)
        .presentationBackground(Color.creamWhite)
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack {
            Button("Cancel") { dismiss() }
                .frame(minWidth: 44, minHeight: 48)
                .accessibilityIdentifier("saved.filters.cancel")
            Spacer()
            if !typeSize.isAccessibilitySize {
                Text(query.category.rawValue)
                    .font(.headline)
                    .foregroundStyle(Color.espressoBrown)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            Button("Reset") {
                MugshotHaptic.selection.play()
                draft = .init()
                citySearch = ""
            }
            .fontWeight(.semibold)
            .frame(minWidth: 44, minHeight: 48)
            .disabled(draft.selected.isEmpty && citySearch.isEmpty)
            .foregroundStyle(draft.selected.isEmpty && citySearch.isEmpty ? Color.roastBrown.opacity(0.55) : Color.mugshotSageText)
            .accessibilityIdentifier("saved.filters.reset")
        }
        .foregroundStyle(Color.mugshotSageText)
        .padding(.top, 12)
        .padding(.horizontal, 20)
        .overlay(alignment: .bottom) { Divider() }
    }

    // Suppress choices that cannot narrow the current category. Keep an
    // existing selection removable even if the library changed since then.
    private func useful(_ options: [SavedCafeFilter]) -> [SavedCafeFilter] {
        options.filter { option in
            query.filters.selected.contains(option) ||
                (entries.contains(where: option.includes) && entries.contains { !option.includes($0) })
        }
    }

    private var visits: [SavedCafeFilter] { useful([.visited, .unvisited, .multipleVisits]) }
    private var scores: [SavedCafeFilter] { useful([.fourPlus, .fourAndHalfPlus, .unrated]) }
    private var details: [SavedCafeFilter] {
        var options: [SavedCafeFilter] = [.imported, .hasNote]
        if query.category != .favorites { options.append(.favorite) }
        if query.category != .wantToTry { options.append(.wantToTry) }
        return useful(options)
    }

    private var cityCounts: [SavedCafeFilter: Int] {
        let counts = entries.reduce(into: [SavedCafeFilter: Int]()) { $0[.city($1.city), default: 0] += 1 }
        return counts.count > 1 || query.filters.selected.contains { $0.group == .cities } ? counts : [:]
    }

    private var groupCount: Int {
        let hasCities = !cityCounts.isEmpty || query.filters.selected.contains { $0.group == .cities }
        return [visits, scores, details].filter { !$0.isEmpty }.count + (hasCities ? 1 : 0)
    }

    private var detents: Set<PresentationDetent> {
        if typeSize >= .xxLarge || heightClass == .compact { return [.large] }
        return groupCount < 3 && cityCounts.count < 4 ? [.medium, .large] : [.fraction(0.82), .large]
    }

    @ViewBuilder private var cities: some View {
        let counts = cityCounts
        let selected = draft.selected.filter { $0.group == .cities }
        let options = Set(counts.keys).union(selected).sorted {
            if $0 == .city(nil) || $1 == .city(nil) { return $1 == .city(nil) && $0 != $1 }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        if !options.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                heading("City")
                if options.count > 6 && showingCities {
                    TextField("Find a city", text: $citySearch)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("saved.filters.citySearch")
                }
                let visible = showingCities
                    ? options.filter { citySearch.isEmpty || $0.title.localizedStandardContains(citySearch) }
                    : options.filter { options.prefix(6).contains($0) || selected.contains($0) }
                if visible.isEmpty { Text("No matching cities").foregroundStyle(Color.roastBrown) }
                TastingLensFlowLayout(spacing: 8) {
                    ForEach(visible, id: \.self) { option in
                        chip(option, count: counts[option, default: 0])
                    }
                }
                if options.count > 6 {
                    Button(showingCities ? "Show fewer cities" : "All \(options.count) cities") {
                        citySearch = ""
                        showingCities.toggle()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(minHeight: 44)
                }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).mugshotDisplay(size: 22)
            .foregroundStyle(Color.espressoBrown)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func group(_ title: String, _ options: [SavedCafeFilter]) -> some View {
        if !options.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                heading(title)
                TastingLensFlowLayout(spacing: 8) {
                    ForEach(options, id: \.self) { option in chip(option) }
                }
            }
        }
    }

    private func chip(_ option: SavedCafeFilter, count: Int? = nil) -> some View {
        let selected = draft.selected.contains(option)
        return Button {
            MugshotHaptic.selection.play()
            draft.toggle(option)
        } label: {
            HStack(spacing: 7) {
                if let symbol = option.symbol {
                    Image(systemName: symbol).font(.footnote)
                }
                Text(option.title).multilineTextAlignment(.leading)
                if let count {
                    Text(count, format: .number)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(selected ? Color.foamWhite : Color.roastBrown)
                }
                if selected { Image(systemName: "checkmark").font(.footnote.bold()) }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(selected ? Color.foamWhite : Color.espressoBrown)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(selected ? Color.mugshotSageText : Color.foamWhite, in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.clear : Color.mugshotLine))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.spokenTitle)
        .accessibilityValue(count.map { MugshotCount.cafes($0) } ?? "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("saved.filters.option.\(option.title)")
    }

    private func footer(count: Int) -> some View {
        let noMatches = count == 0 && !draft.selected.isEmpty
        return VStack(spacing: 8) {
            if noMatches {
                Text("Remove a filter or reset to start over.")
                    .font(.subheadline).foregroundStyle(Color.roastBrown).multilineTextAlignment(.center)
            }
            Button {
                apply(draft)
                dismiss()
            } label: {
                Text(noMatches ? "No matching cafes" : count == 0 ? "Done" : "Show \(MugshotCount.cafes(count))")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(noMatches)
            .accessibilityIdentifier("saved.filters.apply")
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .overlay(alignment: .top) { Divider() }
    }
}
