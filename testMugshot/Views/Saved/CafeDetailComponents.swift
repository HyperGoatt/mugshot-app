import MapKit
import SwiftUI

struct CafeDetailHeader: View {
    let cafe: Cafe
    let openMap: () -> Void
    @State private var copied = false
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(cafe.consumerDisplayName)
                .mugshotDisplay(size: 34)
                .foregroundStyle(Color.espressoBrown)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            let layout = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    if let category = cafe.consumerPlaceCategory {
                        Text(category).font(.subheadline.weight(.medium)).foregroundStyle(Color.mugshotSageText)
                    }
                    if let address = cafe.address.remoteTrimmedNonEmpty {
                        Button {
                            UIPasteboard.general.string = address
                            copied = true
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "mappin.and.ellipse").foregroundStyle(Color.mugshotSageText)
                                Text(address).multilineTextAlignment(.leading)
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                    .foregroundStyle(Color.mugshotSageText)
                                    .accessibilityHidden(true)
                            }
                            .font(.subheadline)
                            .foregroundStyle(Color.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(copied ? "Address copied" : "Copy address")
                        .accessibilityValue(address)
                        .task(id: copied) {
                            guard copied else { return }
                            do { try await Task.sleep(for: .seconds(2)) } catch { return }
                            copied = false
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let point = cafe.location, CLLocationCoordinate2DIsValid(point) {
                    Button(action: openMap) {
                        Map(initialPosition: .region(.init(center: point, latitudinalMeters: 400,
                                                            longitudinalMeters: 400)), interactionModes: []) {
                            Annotation("", coordinate: point) {
                                Image(systemName: "cup.and.saucer.fill").font(.caption2)
                                    .foregroundStyle(Color.foamWhite)
                                    .padding(6).background(Color.mugshotSageText, in: Circle())
                            }
                        }
                        .mapStyle(.standard(pointsOfInterest: .excludingAll))
                        .frame(width: 78, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .allowsHitTesting(false)
                        .id("\(point.latitude),\(point.longitude)")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open in Apple Maps")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CafeScoreBanner: View {
    let rating: VisibleCafeRating
    @State private var showExplanation = false

    var body: some View {
        let score = String(format: "%.1f", (rating.average * 10).rounded() / 10)
        let count = rating.count == 1 ? "1 rating" : "\(rating.count) ratings"
        Button {
            showExplanation = true
        } label: {
            HStack(spacing: 9) {
                MugsyCatalogView(pose: .journalKeeper, rendering: .artwork, fillsArtworkFrame: true)
                    .frame(width: 50, height: 54).accessibilityHidden(true)
                Text(score).mugshotDisplay(size: 28).foregroundStyle(Color.mugshotSageText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mugshot cafe score").font(.subheadline.weight(.semibold))
                    Text(count).font(.footnote).foregroundStyle(Color.roastBrown)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "info.circle").foregroundStyle(Color.mugshotSageText)
            }
            .foregroundStyle(Color.espressoBrown)
            .padding(.leading, 6).padding(.trailing, 14).padding(.vertical, 5)
            .background(Color.mugshotMint.opacity(0.34), in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mugshot cafe score, \(score) out of 5, \(count)")
        .accessibilityHint("How this score is calculated")
        .alert("Mugshot cafe score", isPresented: $showExplanation) {
            Button("Done") {}
        } message: {
            Text("This is the average of shared cafe ratings you can see here. Private ratings, sip scores and Google reviews are excluded.")
        }
    }
}

struct CafeDetailDock: View {
    let cafe: Cafe
    let saving: Bool
    let directions: () -> Void
    let save: () -> Void
    let lists: () -> Void
    let log: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            actions
            actions.labelStyle(.iconOnly)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.espressoBrown)
        .padding(6)
        .frame(maxWidth: 500)
        .background(Color.foamWhite, in: Capsule())
        .shadow(color: Color.espressoBrown.opacity(0.12), radius: 8, y: 2)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Color.creamWhite)
    }

    private var actions: some View {
        HStack(spacing: 4) {
            if let point = cafe.location, CLLocationCoordinate2DIsValid(point) {
                Button(action: directions) {
                    Label("Directions", systemImage: "location.fill")
                        .padding(.horizontal, 12).frame(minWidth: 48, minHeight: 46)
                        .background(Color.mugshotMint, in: Capsule())
                }
            }
            Spacer(minLength: 0)
            Menu {
                Button(action: save) {
                    Label(cafe.wantToTry ? "Remove from Want to Try" : "Want to Try",
                          systemImage: cafe.wantToTry ? "bookmark.slash" : "bookmark")
                }
                Button(action: lists) { Label("Add to list", systemImage: "rectangle.stack") }
            } label: {
                Label(cafe.wantToTry ? "Saved" : "Save", systemImage: cafe.wantToTry ? "bookmark.fill" : "bookmark")
                    .frame(minWidth: 44, minHeight: 46)
                    .contentShape(Rectangle())
            }
            .disabled(saving)
            .accessibilityLabel(cafe.wantToTry ? "Saved" : "Save")
            .accessibilityHint("Want to Try and cafe lists")
            .accessibilityIdentifier("cafe.detail.save")
            Spacer(minLength: 0)
            Button(action: log) {
                Label("Log a Sip", systemImage: "plus")
                    .frame(minWidth: 44, minHeight: 46)
                    .padding(.trailing, 10)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .lineLimit(1)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}
