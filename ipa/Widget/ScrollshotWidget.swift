import WidgetKit
import SwiftUI
import AppIntents

let scrollshotAppGroupID = "group.com.ntonia.scrollshot"
let scrollshotControlStartKey = "controlStartAt"

struct ScrollshotOpenIntent: AppIntent {
    static var title: LocalizedStringResource = "开始滚动长截图"
    static var description = IntentDescription("打开滚动长截图，准备录制")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        UserDefaults(suiteName: scrollshotAppGroupID)?.set(Date().timeIntervalSince1970, forKey: scrollshotControlStartKey)
        return .result()
    }
}

@available(iOS 18.0, *)
struct ScrollshotStartControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.ntonia.scrollshot.control.start") {
            ControlWidgetButton(action: ScrollshotOpenIntent()) {
                Label("滚动长截图", systemImage: "arrow.down.to.line")
            }
        }
        .displayName("滚动长截图")
        .description("打开滚动长截图，准备录制")
    }
}

struct ScrollshotSmallWidgetView: View {
    var body: some View {
        ZStack {
            ContainerRelativeShape()
                .fill(LinearGradient(colors: [Color(red: 0.06, green: 0.62, blue: 0.70), Color(red: 0.20, green: 0.40, blue: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(spacing: 6) {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 30, weight: .bold))
                Text("滚动长截图")
                    .font(.headline)
            }
            .foregroundStyle(.white)
        }
    }
}

struct ScrollshotSmallWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.ntonia.scrollshot.widget.small", provider: Provider()) { entry in
            ScrollshotSmallWidgetView()
                .widgetURL(URL(string: "scrollshot://start"))
        }
        .configurationDisplayName("滚动长截图")
        .description("轻点打开滚动长截图")
        .supportedFamilies([.systemSmall])
    }

    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> SimpleEntry { SimpleEntry(date: Date()) }
        func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> Void) {
            completion(SimpleEntry(date: Date()))
        }
        func getTimeline(in context: Context, completion: @escaping (Timeline<SimpleEntry>) -> Void) {
            completion(Timeline(entries: [SimpleEntry(date: Date())], policy: .never))
        }
    }

    struct SimpleEntry: TimelineEntry {
        let date: Date
    }
}

@main
struct ScrollshotWidgets: WidgetBundle {
    var body: some Widget {
        ScrollshotSmallWidget()
        if #available(iOS 18.0, *) {
            ScrollshotStartControl()
        }
    }
}
