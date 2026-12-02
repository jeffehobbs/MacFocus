import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("MacFocus").font(.headline)
                Spacer()
                Text(model.active == nil ? "Off" : "On")
                    .foregroundStyle(model.active == nil ? .secondary : Color.accentColor)
            }

            if let p = model.active {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    if !p.dock.isEmpty { row("Dock", p.dock.count == 1 ? "1 app" : "\(p.dock.count) apps") }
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

            Divider()

            Button("Focus Settings…") { model.openFocusSettings() }
            Toggle("Open at Login", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }))
                .toggleStyle(.checkbox)

            Divider()

            HStack {
                if model.active != nil {
                    Button("Restore") { model.restoreNow() }
                }
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 240)
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).lineLimit(1).truncationMode(.middle)
        }
    }
}
