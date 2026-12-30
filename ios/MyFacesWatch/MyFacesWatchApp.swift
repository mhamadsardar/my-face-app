import SwiftUI
import HealthKit
@main struct MyFacesWatchApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}
struct ContentView: View {
    var body: some View {
        VStack { Text("MYFaces").font(.headline); Text("Steps • Heart • Battery • Weather").font(.caption2) }
        .task {
            let store = HKHealthStore()
            let types: Set<HKObjectType> = [HKQuantityType(.stepCount), HKQuantityType(.heartRate)]
            _ = try? await store.requestAuthorization(toShare: [], read: types)
        }
    }
}
