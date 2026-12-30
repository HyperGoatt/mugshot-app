import SwiftUI

/// Only the signed-in owner's Journal projection, or the local owner's visits
/// when signed out. A match in a note never makes the note part of a card.
enum JournalSip: Identifiable {
    case account(JournalEntryProjection)
    case local(Visit, Cafe?)

    var id: UUID {
        switch self {
        case .account(let entry): entry.id
        case .local(let visit, _): visit.id
        }
    }

    var date: Date {
        switch self {
        case .account(let entry): entry.date
        case .local(let visit, _): visit.createdAt
        }
    }

    var context: JournalEntryContext {
        switch self {
        case .account(let entry): entry.context
        case .local(let visit, _): visit.context
        }
    }

    var drink: String {
        switch self {
        case .account(let entry): entry.summary.visit.drinkDisplayName
        case .local(let visit, _): visit.journalDrinkName
        }
    }

    var place: String {
        switch self {
        case .account(let entry): return entry.summary.locationTitle
        case .local(let visit, let cafe):
            if visit.context == .cafe, let cafe { return cafe.consumerDisplayName }
            return visit.locationName?.remoteTrimmedNonEmpty ?? visit.context.locationFallback
        }
    }

    func matches(_ query: String) -> Bool {
        query.split(whereSeparator: \.isWhitespace).allSatisfy { word in
            let term = String(word)
            switch self {
            case .account(let entry):
                return entry.matches(term) || entry.summary.locationSubtitle?.localizedStandardContains(term) == true
            case .local(let visit, let cafe):
                let fields: [String?] = [
                    drink, place, cafe?.address, visit.caption, visit.notes, visit.brewMethod,
                    visit.v3Reflection?.sipRawNote, visit.v3Reflection?.contextRawNote,
                    visit.equipment, visit.brewDetails.beans, visit.brewDetails.tags?.joined(separator: " ")
                ]
                return fields.contains { $0?.localizedStandardContains(term) == true }
            }
        }
    }
}

struct JournalThumbnail: View {
    let sip: JournalSip

    var body: some View {
        Color.sandBeige.overlay {
            switch sip {
            case .account(let entry):
                if let url = entry.summary.photoURLs.first {
                    RemotePhotoImageView(urlString: url, placeholderSystemName: "photo")
                } else {
                    fallback
                }
            case .local(let visit, _):
                if let path = visit.posterImagePath ?? visit.photos.first {
                    PhotoImageView(photoPath: path)
                } else {
                    fallback
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var fallback: some View {
        MugsyCatalogView(pose: .journalKeeper, rendering: .artwork, fillsArtworkFrame: true)
            .padding(.vertical, 5)
            .accessibilityLabel("No sip photo")
    }
}

struct JournalSipCard: View {
    let sip: JournalSip
    var onCafeTap: (() -> Void)?
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var size
    @ScaledMetric(relativeTo: .title3) private var titleSize: CGFloat = 20
    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 14

    var body: some View {
        if let onCafeTap {
            card
                .contextMenu {
                    Button(action: onCafeTap) { Label("Open cafe", systemImage: "storefront") }
                }
                .accessibilityAction(named: "Open cafe", onCafeTap)
        } else {
            card
        }
    }

    private var card: some View {
        Button(action: open) {
            HStack(spacing: 13) {
                if !size.isAccessibilitySize {
                    JournalThumbnail(sip: sip).frame(width: 64, height: 64)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(sip.drink)
                        .font(.system(size: titleSize, design: .serif))
                        .tracking(-0.22)
                        .lineLimit(size.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.88)
                    Text(sip.place)
                        .font(.system(size: labelSize, weight: .medium))
                        .foregroundStyle(Color.roastBrown)
                        .lineLimit(size.isAccessibilitySize ? nil : 1)
                    ratings.padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(minHeight: 84)
            .multilineTextAlignment(.leading)
            .foregroundStyle(Color.espressoBrown)
            .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(Color.mugshotLine.opacity(0.86), lineWidth: 0.7)
            }
            .shadow(color: Color.espressoBrown.opacity(0.064), radius: 7, y: 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("journal.sip.\(sip.id.uuidString)")
        .accessibilityHint("Opens sip details")
    }

    @ViewBuilder private var ratings: some View {
        switch sip {
        case .account(let entry):
            JournalCardScores(values: SipCardRatings(entry: entry))
        case .local(let visit, _):
            JournalCardScores(values: SipCardRatings(visit: visit))
        }
    }
}

struct JournalCardScores: View {
    let values: SipCardRatings
    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 14

    var body: some View {
        HStack(spacing: 16) {
            rating("Sip", icon: "cup.and.saucer.fill", value: values.sip)
            if let score = values.cafe {
                rating("Cafe", icon: "storefront.fill", value: score)
            }
        }
    }

    private func rating(_ name: String, icon: String, value: Double) -> some View {
        let score = value > 0 ? String(format: "%.1f", value) : "–"
        return HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: labelSize * 0.86, weight: .medium))
                .foregroundStyle(Color.mugshotSageText)
                .frame(width: labelSize + 2)
            Text(score).font(.system(size: labelSize, weight: .medium)).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value > 0 ? "\(name) score \(score) out of 5" : "\(name) unrated")
    }
}

struct JournalTitleBar: View {
    var mode: JournalBrowserMode?
    var back: (() -> Void)?
    let calendar: () -> Void
    let search: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 34

    var body: some View {
        HStack(spacing: 6) {
            if let back { control("chevron.left", "Back", action: back) }
            Text(back == nil ? "Journal" : "All sips")
                .font(.system(size: titleSize, design: .serif))
                .tracking(-0.52)
                .minimumScaleFactor(0.75)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(back == nil ? "mugshot.screen.title.journal" : "journal.allSips")
            Spacer(minLength: 0)
            control("calendar", "Calendar", selected: mode == .calendar, action: calendar)
            control("magnifyingglass", "Search sips", selected: mode == .search, action: search)
        }
        .padding(.leading, back == nil ? 17 : 10)
        .padding(.trailing, 14)
        .frame(minHeight: 62)
        .foregroundStyle(Color.espressoBrown)
    }

    private func control(_ icon: String, _ label: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .frame(width: 40, height: 40)
                .background(selected ? Color.mugshotMint.opacity(0.35) : Color.foamWhite, in: Circle())
                .overlay { Circle().strokeBorder(Color.espressoBrown.opacity(0.08), lineWidth: 0.66) }
                .shadow(color: Color.espressoBrown.opacity(0.055), radius: 2.5, y: 1)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
