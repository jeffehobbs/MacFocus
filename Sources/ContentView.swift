import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("MacFocus").font(.headline)
                Spacer()
                Text(model.focusName ?? "Off")
                    .foregroundStyle(model.focusName == nil ? .secondary : Color.accentColor)
                    .lineLimit(1)
            }

            if !model.hasFullDiskAccess {
                Button {
                    model.openFullDiskAccessSettings()
                } label: {
                    Label("Allow Full Disk Access…", systemImage: "lock")
                }
                .help("Needed to tell Focuses apart.")
            }

            if let version = updater.updateAvailable {
                Button {
                    updater.checkForUpdates()
                } label: {
                    Label("MacFocus \(version) is available…", systemImage: "arrow.down.circle")
                }
            }

            Divider()

            Toggle("Open at Login", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }))
                .toggleStyle(.checkbox)

            Divider()

            HStack {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheck)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 240)
        .onAppear { model.refreshAccess() }
    }
}
