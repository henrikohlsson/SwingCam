import SwiftData
import SwiftUI
import SwingCore

/// Saved sessions, newest first. Tap to make one the current session.
struct SessionListView: View {
    @ObservedObject var model: DisplayModel
    let onOpen: () -> Void

    @Query(sort: \SessionRecord.startedAt, order: .reverse) private var sessions: [SessionRecord]

    var body: some View {
        List {
            Section {
                Button {
                    model.startNewSession()
                    onOpen()
                } label: {
                    Label("New session", systemImage: "plus.circle.fill")
                        .foregroundStyle(Theme.accent)
                }
                .listRowBackground(Theme.tile)
            }

            Section {
                ForEach(sessions) { session in
                    Button {
                        model.select(session)
                        onOpen()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.title).foregroundStyle(.white)
                                Text(summary(session))
                                    .font(.caption)
                                    .foregroundStyle(Theme.label)
                            }
                            Spacer()
                            if session.id == model.currentSession?.id {
                                Text("CURRENT")
                                    .font(.caption2.bold())
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .listRowBackground(Theme.tile)
                    .swipeActions {
                        Button(role: .destructive) {
                            model.delete(session)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            } footer: {
                Text("Swipe left to delete a session.")
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func summary(_ session: SessionRecord) -> String {
        let count = session.shots.count
        let clubs = Set(session.shots.compactMap(\.club))
        let clubText = Club.allCases.filter(clubs.contains).map(\.shortName).joined(separator: " ")
        return "\(count) shot\(count == 1 ? "" : "s")" + (clubText.isEmpty ? "" : " · \(clubText)")
    }
}
