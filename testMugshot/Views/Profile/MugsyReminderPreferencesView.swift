import SwiftUI

struct MugsyReminderCard: View {
    let invitation: Bool
    let onOpen: () -> Void
    let onDismiss: () -> Void
    var onViewed: () -> Void = {}
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            MugsyCatalogView(pose: invitation ? .welcomeWave : .journalKeeper, rendering: .artwork)
                .frame(width: 62, height: 76).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(invitation ? "A little nudge from Mugsy?" : "Mugsy saved you a seat.")
                    .font(.system(.headline, design: .serif)).foregroundStyle(Color.espressoBrown)
                Text(invitation ? "Occasional reminders. Three a week at most." :
                    "Had a sip worth keeping? There’s no catching up to do.")
                    .font(.caption).foregroundStyle(Color.roastBrown)
                Button(invitation ? "Choose reminders" : "Keep a memory", action: onOpen)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                    .frame(minHeight: 44).accessibilityIdentifier("mugsy.card.open")
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDismiss) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                .foregroundStyle(Color.roastBrown).accessibilityLabel(invitation ? "Not now" : "Dismiss reminder")
                .accessibilityIdentifier("mugsy.card.dismiss")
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
            Button(action: onClose) { Image(systemName: "xmark").frame(width: 44, height: 44) }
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
            Button("Try again", action: onRetry).font(.caption.weight(.semibold)).frame(minHeight: 44)
        }
        .foregroundStyle(Color.espressoBrown).padding(.horizontal, 20)
        .background(Color.mugshotMint.opacity(0.45))
        .accessibilityIdentifier("mugsy.destination.retry")
    }
}
