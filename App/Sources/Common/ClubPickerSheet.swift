import SwiftUI
import SwingCore

/// All clubs as a grid of big buttons, so they fit on screen without
/// scrolling in portrait and landscape (a 15-item menu does not).
struct ClubPickerSheet: View {
    @Binding var selection: Club
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(Club.allCases) { club in
                        Button {
                            selection = club
                            dismiss()
                        } label: {
                            VStack(spacing: 2) {
                                Text(club.shortName)
                                    .font(.title2.bold())
                                Text(club.displayName)
                                    .font(.caption2)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity, minHeight: 64)
                            .foregroundStyle(club == selection ? .black : .white)
                            .background(club == selection ? Theme.accent : Theme.tile,
                                        in: RoundedRectangle(cornerRadius: 12))
                        }
                        .accessibilityIdentifier("club.\(club.rawValue)")
                    }
                }
                .padding(16)
            }
            .background(Color.black)
            .navigationTitle("Club")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }
}
