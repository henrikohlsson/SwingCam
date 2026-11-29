import SwiftUI

/// TrackMan-style dark palette.
enum Theme {
    static let accent = Color.orange
    static let label = Color(white: 0.55)
    static let tile = Color(white: 0.11)
    static let good = Color.green
    static let warning = Color.yellow
    static let bad = Color.red
}

/// Small pill showing the connection state.
struct ConnectionBadge: View {
    let peers: [String]
    let isSearching: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(peers.isEmpty ? (isSearching ? Theme.warning : Theme.bad) : Theme.good)
                .frame(width: 10, height: 10)
            Text(text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.tile, in: Capsule())
    }

    private var text: String {
        if !peers.isEmpty { return "Connected: " + peers.joined(separator: ", ") }
        return isSearching ? "Searching…" : "Offline"
    }
}
