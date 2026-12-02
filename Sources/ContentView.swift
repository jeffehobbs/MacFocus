import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("MacFocus").font(.headline)
                Spacer()
                Text(model.focusName ?? "Off")
                    .foregroundStyle(model.focusName == nil ? .secondary : Color.accentColor)
                    .lineLimit(1)
            }

            if let p = model.active, !p.isEmpty {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    if let pic = p.picture { row("Desktop", PictureLibrary.name(of: URL(fileURLWithPath: pic))) }
                    if let b = p.browser { row("Browser", AppCatalog.app(bundleID: b)?.name ?? b) }
                }
                .font(.callout)
            }

            if !model.isInApplicationsFolder {
                Label("Move to /Applications", systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .help("Focus Filters only appear for apps in /Applications.")
            }

            if !model.hasFullDiskAccess {
                Button {
                    model.openFullDiskAccessSettings()
                } label: {
                    Label("Allow Full Disk Access…", systemImage: "lock")
                }
                .help("Needed to tell Focuses apart, so each keeps its own Dock.")
            }

            Divider()

            Button("Focus Settings…") { model.openFocusSettings() }
            Toggle("Open at Login", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }))
                .toggleStyle(.checkbox)

            Divider()

            HStack {
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 240)
        .onAppear { model.refreshAccess() }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).lineLimit(1).truncationMode(.middle)
        }
    }
}
