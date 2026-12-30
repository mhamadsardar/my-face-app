import WidgetKit
import SwiftUI
import HealthKit
import WatchKit

// Bundle IDs referenced by meridian-sample.watchface:
// container: com.mohammed.myfaces.watchkitapp
// extension: com.mohammed.myfaces.watchkitapp.watchkitextension
// Kinds: steps / heart / battery / weather  (accessoryCircular)

struct Entry: TimelineEntry { let date: Date; let value: String; let label: String; let icon: String }

func healthValue(_ type: HKQuantityTypeIdentifier, unit: HKUnit, today: Bool) async -> Double {
    let store = HKHealthStore()
    guard let qt = HKQuantityType.quantityType(forIdentifier: type) else { return 0 }
    _ = try? await store.requestAuthorization(toShare: [], read: [qt])
    let start = Calendar.current.startOfDay(for: Date())
    let pred = today ? HKQuery.predicateForSamples(withStart: start, end: Date()) : nil
    return await withCheckedContinuation { cont in
        let q = HKStatisticsQuery(quantityType: qt, quantitySamplePredicate: pred,
            options: today ? .cumulativeSum : .discreteMostRecent) { _, stats, _ in
            let v = today ? stats?.sumQuantity()?.doubleValue(for: unit)
                          : stats?.mostRecentQuantity()?.doubleValue(for: unit)
            cont.resume(returning: v ?? 0)
        }
        store.execute(q)
    }
}

struct Provider: TimelineProvider {
    let kind: String
    func placeholder(in context: Context) -> Entry { Entry(date: .now, value: "--", label: kind, icon: "circle") }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        Task { completion(await entry()) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let e = await entry()
            completion(Timeline(entries: [e], policy: .after(Date().addingTimeInterval(900))))
        }
    }
    func entry() async -> Entry {
        switch kind {
        case "steps":
            let v = await healthValue(.stepCount, unit: .count(), today: true)
            return Entry(date: .now, value: "\(Int(v))", label: "STEPS", icon: "figure.walk")
        case "heart":
            let v = await healthValue(.heartRate, unit: HKUnit.count().unitDivided(by: .minute()), today: false)
            return Entry(date: .now, value: v > 0 ? "\(Int(v))" : "--", label: "BPM", icon: "heart.fill")
        case "battery":
            WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
            let v = Int(WKInterfaceDevice.current().batteryLevel * 100)
            return Entry(date: .now, value: v >= 0 ? "\(v)%" : "--", label: "BATT", icon: "battery.100")
        default: // weather: needs WeatherKit entitlement + location; placeholder until signed
            return Entry(date: .now, value: "--°", label: "WEATHER", icon: "cloud.sun.fill")
        }
    }
}

struct ComplicationView: View {
    var entry: Entry
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(systemName: entry.icon).font(.caption2).foregroundStyle(.red)
                Text(entry.value).font(.system(size: 13, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
                Text(entry.label).font(.system(size: 7)).foregroundStyle(.secondary)
            }
        }.containerBackground(.black, for: .widget)
    }
}

struct StepsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "steps", provider: Provider(kind: "steps")) { ComplicationView(entry: $0) }
            .configurationDisplayName("Steps").supportedFamilies([.accessoryCircular])
    }
}
struct HeartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "heart", provider: Provider(kind: "heart")) { ComplicationView(entry: $0) }
            .configurationDisplayName("Heart Rate").supportedFamilies([.accessoryCircular])
    }
}
struct BatteryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "battery", provider: Provider(kind: "battery")) { ComplicationView(entry: $0) }
            .configurationDisplayName("Battery").supportedFamilies([.accessoryCircular])
    }
}
struct WeatherWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "weather", provider: Provider(kind: "weather")) { ComplicationView(entry: $0) }
            .configurationDisplayName("Weather").supportedFamilies([.accessoryCircular])
    }
}

@main
struct MyFacesComplications: WidgetBundle {
    var body: some Widget { StepsWidget(); HeartWidget(); BatteryWidget(); WeatherWidget() }
}
