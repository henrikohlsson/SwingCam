import SwiftData
import SwiftUI
import SwingCore

/// Display mode: TrackMan-style tabs for live shot, session table, charts and history.
struct DisplayHomeView: View {
    let onSwitchRole: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = DisplayModel()
    @State private var tab = Tab.live
    @State private var showLog = false

    enum Tab: Hashable {
        case live, table, charts, sessions
    }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                LiveView(model: model)
                    .modifier(DisplayChrome(model: model, title: "Live", onSwitchRole: onSwitchRole, showLog: $showLog))
            }
            .tabItem { Label("Live", systemImage: "scope") }
            .tag(Tab.live)

            NavigationStack {
                SessionTableView(model: model, session: model.currentSession)
                    .modifier(DisplayChrome(model: model, title: "Session", onSwitchRole: onSwitchRole, showLog: $showLog))
            }
            .tabItem { Label("Session", systemImage: "tablecells") }
            .tag(Tab.table)

            NavigationStack {
                ChartsView(session: model.currentSession)
                    .modifier(DisplayChrome(model: model, title: "Charts", onSwitchRole: onSwitchRole, showLog: $showLog))
            }
            .tabItem { Label("Charts", systemImage: "chart.bar.xaxis") }
            .tag(Tab.charts)

            NavigationStack {
                SessionListView(model: model, onOpen: { tab = .table })
                    .modifier(DisplayChrome(model: model, title: "Sessions", onSwitchRole: onSwitchRole, showLog: $showLog))
            }
            .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
            .tag(Tab.sessions)
        }
        .tint(Theme.accent)
        .sheet(isPresented: $showLog) { LogView() }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            model.attach(context)
        }
        .onDisappear {
            model.peer.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.peer.restartDiscovery() }
        }
        .onChange(of: model.latestShotID) { _, id in
            // Jump to the live view when a new shot arrives.
            if id != nil, tab == .charts || tab == .sessions { tab = .live }
        }
    }
}

/// Shared header and toolbar for every display tab.
struct DisplayChrome: ViewModifier {
    @ObservedObject var model: DisplayModel
    let title: String
    let onSwitchRole: () -> Void
    @Binding var showLog: Bool

    @AppStorage(DisplayModel.selectedClubKey) private var selectedClub: Club = .iron7
    @AppStorage("speedUnit") private var speedUnit: SpeedUnit = .mph
    @AppStorage("distanceUnit") private var distanceUnit: DistanceUnit = .meters
    @State private var showClubPicker = false

    func body(content: Content) -> some View {
        content
            .background(Color.black)
            .safeAreaInset(edge: .top) {
                StatusHeader(model: model, peer: model.peer)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
                    .background(Color.black)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button { model.startNewSession() } label: { Label("New session", systemImage: "plus") }
                        Button { model.addFakeShot() } label: { Label("Add test shot", systemImage: "wand.and.stars") }
                        Button { showLog = true } label: { Label("Show log", systemImage: "doc.text.magnifyingglass") }
                        Divider()
                        Button(action: onSwitchRole) { Label("Switch role", systemImage: "arrow.left.arrow.right") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Menu")
                }
                ToolbarItem(placement: .principal) {
                    Button {
                        showClubPicker = true
                    } label: {
                        HStack(spacing: 4) {
                            Text(selectedClub.displayName).font(.headline)
                            Image(systemName: "chevron.down").font(.caption.bold())
                        }
                        .foregroundStyle(Theme.accent)
                    }
                    .accessibilityLabel("Club")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Speed", selection: $speedUnit) {
                            ForEach(SpeedUnit.allCases) { Text($0.label).tag($0) }
                        }
                        Picker("Distance", selection: $distanceUnit) {
                            ForEach(DistanceUnit.allCases) { Text($0.label).tag($0) }
                        }
                    } label: {
                        Image(systemName: "ruler")
                    }
                    .accessibilityLabel("Units")
                }
            }
            .sheet(isPresented: $showClubPicker) {
                ClubPickerSheet(selection: $selectedClub)
            }
    }
}

/// Connection badge plus the camera heartbeat.
struct StatusHeader: View {
    @ObservedObject var model: DisplayModel
    @ObservedObject var peer: PeerConnection

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            HStack(spacing: 8) {
                ConnectionBadge(peers: peer.connectedPeers, isSearching: peer.isRunning)
                Spacer(minLength: 0)
                if let status = model.status, let at = model.lastStatusAt {
                    let stale = timeline.date.timeIntervalSince(at) > 3
                    HStack(spacing: 8) {
                        Text(stale ? "NO SIGNAL" : status.state.label)
                            .foregroundStyle(stale ? Theme.bad : .white)
                        if let battery = status.batteryLevel {
                            Label("\(Int(battery * 100))%", systemImage: status.isCharging ? "battery.100.bolt" : "battery.50")
                        }
                        if status.thermal == .serious || status.thermal == .critical {
                            Image(systemName: "thermometer.high").foregroundStyle(Theme.bad)
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                }
            }
        }
    }
}
