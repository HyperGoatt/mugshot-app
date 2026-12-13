import SwiftUI

struct MugsyReminderCard: View {
    let invitation: Bool
    let onOpen: () -> Void
    let onDismiss: () -> Void
    var onViewed: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if !textSize.isAccessibilitySize {
                MugsyCatalogView(pose: invitation ? .welcomeWave : .journalKeeper, rendering: .artwork)
                    .frame(width: 62, height: 76)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    Text(invitation ? "A little nudge from Mugsy?" : "Mugsy saved you a seat.")
                        .font(.system(.headline, design: .serif))
                        .foregroundStyle(Color.espressoBrown)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.body.weight(.medium))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(Color.roastBrown)
                    .accessibilityLabel(invitation ? "Not now" : "Dismiss reminder")
                    .accessibilityIdentifier("mugsy.card.dismiss")
                }
                Text(invitation ? "Occasional reminders. Three a week at most." :
                    "Had a sip worth keeping? There’s no catching up to do.")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: onOpen) {
                    Text(invitation ? "Choose reminders" : "Keep a memory")
                        .font(.body.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(Color.mugshotSageText)
                .accessibilityIdentifier("mugsy.card.open")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Color.mugshotMint.opacity(0.45), in: RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 16).padding(.bottom, 8)
        .onAppear(perform: onViewed)
    }
}

struct MugsyWeeklyPresentation: Identifiable {
    let ownerID: UUID
    let window: WeeklyPourWindow
    var id: Date { window.end }
}

struct MugsyReminderContextBar: View {
    let intent: MugsyNotificationIntent
    let onSettings: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack {
            Button(action: onSettings) {
                Label("Notification settings", systemImage: "bell")
                    .font(.caption.weight(.semibold)).frame(minHeight: 44)
            }.accessibilityIdentifier("mugsy.destination.controls")
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
                .accessibilityLabel("Dismiss reminder controls")
        }
        .foregroundStyle(Color.mugshotSageText).padding(.horizontal, 20)
        .background(Color.creamWhite)
    }
}

struct MugsyReminderRouteStatus: View {
    let message: String
    let onRetry: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark").accessibilityHidden(true)
            Text(message).font(.caption).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onRetry) {
                Text("Try again")
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
        .foregroundStyle(Color.espressoBrown).padding(.horizontal, 20)
        .background(Color.mugshotMint.opacity(0.45))
        .accessibilityIdentifier("mugsy.destination.retry")
    }
}
