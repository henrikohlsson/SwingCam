import SwiftUI
import SwingCore

/// Pipeline smoke test screen. Replaced by the role picker in milestone 2.
struct ContentView: View {
    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "figure.golf")
                    .font(.system(size: 72))
                    .foregroundStyle(.orange)
                Text(SwingCoreInfo.greeting())
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                Text("App \(appVersion)")
                    .font(.footnote)
                    .foregroundStyle(.gray)
            }
            .padding()
        }
    }
}

#Preview {
    ContentView()
}
