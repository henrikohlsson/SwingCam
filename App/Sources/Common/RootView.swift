import SwiftUI

/// Shows the role picker on first launch, then goes straight to the
/// remembered role. Both modes have a button to come back here.
struct RootView: View {
    @AppStorage(AppRole.storageKey) private var roleRaw: String = ""

    var body: some View {
        switch AppRole(rawValue: roleRaw) {
        case .camera:
            CameraHomeView(onSwitchRole: { roleRaw = "" })
        case .display:
            DisplayHomeView(onSwitchRole: { roleRaw = "" })
        case nil:
            RolePickerView { role in
                AppLog.shared.log("Role selected: \(role.rawValue)")
                roleRaw = role.rawValue
            }
        }
    }
}

struct RolePickerView: View {
    let onPick: (AppRole) -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Image(systemName: "figure.golf")
                        .font(.system(size: 56))
                        .foregroundStyle(Theme.accent)
                    Text("SwingCam")
                        .font(.largeTitle.bold())
                        .foregroundStyle(.white)
                    Text("What does this phone do?")
                        .foregroundStyle(Theme.label)
                }
                .padding(.bottom, 16)

                ForEach(AppRole.allCases) { role in
                    Button {
                        onPick(role)
                    } label: {
                        HStack(spacing: 16) {
                            Image(systemName: role.systemImage)
                                .font(.title)
                                .frame(width: 44)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(role.title).font(.title2.bold())
                                Text(role.subtitle)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.label)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.label)
                        }
                        .foregroundStyle(.white)
                        .padding(20)
                        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .accessibilityIdentifier("role.\(role.rawValue)")
                }

                Spacer()
                Text("Version \(AppInfo.versionString)")
                    .font(.caption)
                    .foregroundStyle(Theme.label)
            }
            .padding(24)
        }
    }
}
