import SwiftUI
import WidgetKit

@main
struct MugshotWidgets: WidgetBundle {
    var body: some Widget {
        MugshotQuickSipWidget()
    }
}

private struct MugshotWidgetEntry: TimelineEntry {
    let date: Date
}

private struct MugshotWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> MugshotWidgetEntry { MugshotWidgetEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (MugshotWidgetEntry) -> Void) {
        completion(MugshotWidgetEntry(date: Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MugshotWidgetEntry>) -> Void) {
        completion(Timeline(entries: [MugshotWidgetEntry(date: Date())], policy: .never))
    }
}

private struct MugshotQuickSipWidget: Widget {
    let kind = "MugshotQuickSipWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MugshotWidgetProvider()) { _ in
            MugshotWidgetView()
                .containerBackground(for: .widget) { Color.creamWhite }
        }
        .configurationDisplayName("Quick Sip")
        .description("Start a cafe or Home sip in Mugshot.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct MugshotWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .systemSmall {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 4) {
                    Text("Mugshot")
                        .font(.system(.body, design: .serif))
                        .tracking(-0.2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.mugshotSageText)
                        .widgetAccentable()
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                Text("Log a cafe sip")
                    .font(.system(.title2, design: .serif))
                    .tracking(-0.2)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(Color.espressoBrown)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Log a cafe sip in Mugshot")
            .accessibilityAddTraits(.isLink)
            .widgetURL(URL(string: "mugshot://cafe-sip"))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Log a sip")
                    .font(.system(.title2, design: .serif))
                    .tracking(-0.2)
                    .foregroundStyle(Color.espressoBrown)
                    .accessibilityAddTraits(.isHeader)
                Divider()
                HStack(alignment: .top, spacing: 4) {
                    widgetAction("Cafe", icon: "mappin.and.ellipse", route: "cafe-sip")
                    widgetAction("Home", icon: "house.fill", route: "home-sip")
                    widgetAction("Repeat", icon: "arrow.clockwise", route: "repeat-sip")
                    widgetAction("Camera", icon: "camera.fill", route: "camera")
                }
            }
        }
    }

    private func widgetAction(_ title: String, icon: String, route: String) -> some View {
        Link(destination: URL(string: "mugshot://\(route)")!) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(Color.mugshotSageText)
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.espressoBrown)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 54, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
    }
}
