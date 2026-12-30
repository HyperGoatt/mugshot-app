import SwiftUI

enum JournalBrowserMode: Hashable {
    case calendar, list, search
}

/// Use local calendar boundaries, including the user's first weekday and DST.
/// Months without any sips are skipped when paging through a sparse journal.
struct JournalCalendarPage {
    let month: Date
    let previous: Date?
    let next: Date?
    let offset: Int
    let dates: [Date]
    let weekdays: [String]
    let byDay: [Date: [JournalSip]]
    let entries: [JournalSip]

    init(sips: [JournalSip], month selection: Date?, calendar: Calendar = .current) {
        let groups = Dictionary(grouping: sips) {
            calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date
        }
        let months = groups.keys.sorted()
        let chosen = selection.flatMap { groups[$0] == nil ? nil : $0 }
            ?? months.last ?? calendar.dateInterval(of: .month, for: .now)?.start ?? .now
        month = chosen
        previous = months.last { $0 < chosen }
        next = months.first { $0 > chosen }
        offset = (calendar.component(.weekday, from: chosen) - calendar.firstWeekday + 7) % 7
        let labels = calendar.veryShortStandaloneWeekdaySymbols
        weekdays = (0..<7).map { labels[($0 + calendar.firstWeekday - 1) % 7] }
        let count = calendar.range(of: .day, in: .month, for: chosen)?.count ?? 0
        dates = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: chosen) }
        entries = (groups[chosen] ?? []).sorted { $0.date > $1.date }
        byDay = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }
    }
}

struct JournalPhotoCalendar: View {
    let sips: [JournalSip]
    let open: (JournalSip) -> Void
    let showList: () -> Void
    @State private var month: Date?
    @State private var day: Date?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    var body: some View {
        let page = JournalCalendarPage(sips: sips, month: month)
        let selected = day.flatMap { page.byDay[$0] }
        let items = selected ?? page.entries
        VStack(spacing: 9) {
            HStack(spacing: 0) {
                Text(page.month, format: .dateTime.month(.wide).year())
                    .font(.system(.title2, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, 5)
                Spacer(minLength: 2)
                arrow("chevron.left", "Previous month", page.previous)
                arrow("chevron.right", "Next month", page.next)
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Text(page.weekdays[i])
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .accessibilityHidden(true)
                }
                ForEach(7..<(7 + page.offset), id: \.self) { _ in Color.clear.frame(height: 1) }
                ForEach(page.dates, id: \.self) { date in
                    cell(date, entries: page.byDay[date] ?? [])
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Color.mugshotLine, lineWidth: 0.65) }
        .shadow(color: Color.espressoBrown.opacity(0.05), radius: 7, y: 3)
        HStack {
            Group {
                if selected != nil, let day {
                    Text(day, format: .dateTime.weekday(.wide).month(.wide).day())
                } else {
                    Text(MugshotCount.sips(items.count))
                }
            }
            .font(.system(.title2, design: .serif))
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 6)
            Button {
                if selected == nil { showList() } else { day = nil }
            } label: {
                Text(selected == nil ? "Show list" : "Show month")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
        }
        .padding(.horizontal, 2)
        ForEach(items) { sip in
            JournalSipCard(sip: sip) { open(sip) }
        }
    }

    private func arrow(_ symbol: String, _ label: String, _ target: Date?) -> some View {
        Button {
            month = target
            day = nil
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(target == nil)
        .opacity(target == nil ? 0.2 : 1)
        .accessibilityLabel(label)
    }

    @ViewBuilder private func cell(_ date: Date, entries: [JournalSip]) -> some View {
        let number = Text(date, format: .dateTime.day()).monospacedDigit()
        if let first = entries.first {
            Button {
                day = day == date ? nil : date
            } label: {
                JournalThumbnail(sip: first)
                    .accessibilityHidden(true)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12).fill(Color.espressoBrown.opacity(0.45))
                        number.font(.subheadline.weight(.semibold)).foregroundStyle(Color.foamWhite)
                            .shadow(color: Color.espressoBrown, radius: 2)
                    }
                    .overlay {
                        if day == date {
                            RoundedRectangle(cornerRadius: 13).stroke(Color.mugshotSageText, lineWidth: 2.5)
                                .padding(-1)
                        }
                    }
                    .frame(maxWidth: 43, minHeight: 43, maxHeight: 43)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(date.formatted(date: .complete, time: .omitted)), \(MugshotCount.sips(entries.count)), \(first.drink)")
            .accessibilityIdentifier("journal.day.\(first.id.uuidString)")
            .accessibilityAddTraits(day == date ? .isSelected : [])
        } else {
            number.font(.subheadline).foregroundStyle(Color.roastBrown.opacity(0.6))
                .frame(minHeight: 44).accessibilityHidden(true)
        }
    }
}

struct JournalSipBrowser: View {
    let sips: [JournalSip]
    let isLoading: Bool
    let loadError: String?
    @State var mode: JournalBrowserMode
    @State var selection: JournalTabView.JournalFilter
    @ObservedObject var dataManager: DataManager
    let owner: UUID?
    let onRepeat: (RemoteVisitDetail) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selectedID: UUID?
    @FocusState private var focused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    JournalTitleBar(
                        mode: mode, back: { dismiss() },
                        calendar: { switchMode(.calendar) },
                        search: { switchMode(.search) }
                    )
                    .id("top")
                    if mode == .search { searchBox }
                    if sips.isEmpty {
                        if isLoading {
                            MugshotLoadingState(layout: .journal, count: 3, label: "Loading sips")
                                .padding(.horizontal, 16)
                        } else if let loadError {
                            Label(loadError, systemImage: "exclamationmark.circle")
                                .foregroundStyle(Color.roastBrown)
                                .padding(16)
                        } else {
                            JournalEmptyState(filter: "All").padding(.horizontal, 16)
                        }
                    } else if mode == .calendar {
                        LazyVStack(spacing: 10) {
                            JournalPhotoCalendar(sips: sips, open: { selectedID = $0.id }) {
                                switchMode(.list)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                    } else {
                        Section {
                            results
                        } header: {
                            JournalFilterBar(selection: $selection)
                                .padding(.horizontal, 16).padding(.vertical, 8)
                                .background(Color.creamWhite)
                        }
                    }
                }
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 115)
            }
            .onChange(of: mode) { _, _ in proxy.scrollTo("top", anchor: .top) }
            .onChange(of: selection) { _, _ in proxy.scrollTo("top", anchor: .top) }
            .onChange(of: query) { _, _ in proxy.scrollTo("top", anchor: .top) }
        }
        .foregroundStyle(Color.espressoBrown)
        .background(Color.creamWhite)
        .scrollDismissesKeyboard(.interactively)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $selectedID) { id in
            if let sip = sips.first(where: { $0.id == id }) {
                switch sip {
                case .account(let entry):
                    RemoteVisitDetailView(
                        visitId: id, initialSummary: entry.summary, currentUserId: owner, dataManager: dataManager,
                        onRepeat: { detail in selectedID = nil; onRepeat(detail) }
                    )
                case .local(let visit, _):
                    VisitDetailView(visit: visit, dataManager: dataManager)
                }
            } else {
                ContentUnavailableView("Sip unavailable", systemImage: "cup.and.saucer")
                    .toolbar(.visible, for: .navigationBar)
            }
        }
    }

    private func switchMode(_ newMode: JournalBrowserMode) {
        if mode == newMode { dismiss(); return }
        query = ""
        mode = newMode
    }

    private var searchBox: some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.roastBrown).accessibilityHidden(true)
                TextField("Drinks, cafes, notes", text: $query)
                    .accessibilityIdentifier("journal.search")
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onAppear { focused = true }
                if !query.isEmpty {
                    Button { query = ""; focused = true } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel("Clear search")
                }
            }
            .padding(.leading, 12).frame(minHeight: 44)
            .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(focused ? Color.mugshotSage : Color.mugshotLine, lineWidth: 0.8)
            }
            Button {
                dismiss()
            } label: {
                Text("Cancel")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.bottom, 6)
    }

    private var results: some View {
        let matches = sips.filter { selection.includes($0.context) && $0.matches(query) }
        let groups = Dictionary(grouping: matches) { Calendar.current.startOfDay(for: $0.date) }
        return LazyVStack(alignment: .leading, spacing: 10) {
            if matches.isEmpty {
                ContentUnavailableView {
                    Label("No matching sips", systemImage: "magnifyingglass")
                } description: {
                    Text("Try another drink, cafe or word from your notes.")
                } actions: {
                    Button("Clear search") {
                        selection = .all
                        query = ""
                        focused = mode == .search
                    }.buttonStyle(SecondaryButtonStyle())
                }
            }
            ForEach(groups.keys.sorted(by: >), id: \.self) { day in
                Text(day, format: .dateTime.weekday(.wide).month(.wide).day().year())
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 8)
                ForEach(groups[day] ?? []) { sip in
                    JournalSipCard(sip: sip) { selectedID = sip.id }
                }
            }
        }.padding(.horizontal, 16)
    }
}
