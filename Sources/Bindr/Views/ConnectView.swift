import SwiftUI
import BindrCore

/// "Which AI do you study with?": one click to connect Claude or ChatGPT.
struct ConnectView: View {
    @EnvironmentObject var model: AppModel
    var showsHeader = true
    @State private var justConnected: AIApp?

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader {
                ScreenHeader(title: "Connect your AI", back: model.pop)
                Divider()
            }
            ConnectPanel(justConnected: $justConnected)
                .padding(16)
            Spacer()
        }
    }
}

struct ConnectPanel: View {
    @EnvironmentObject var model: AppModel
    @Binding var justConnected: AIApp?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Which AI do you study with?").font(.title3.weight(.semibold))
            HStack(spacing: 12) {
                ForEach(AIApp.allCases) { app in
                    appCard(app)
                }
            }
            if let app = justConnected {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Almost done: restart \(app.title) so it can see your library.", systemImage: "arrow.clockwise")
                        .font(.callout)
                    Button("Restart \(app.title)") { model.restart(app) }
                        .buttonStyle(.borderedProminent)
                    Text("When \(app.title) asks whether to allow Bindr's tools, click Allow. You may also see a popup about your Documents folder: click Allow there too.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .card(padding: 12)
            }
            VStack(alignment: .leading, spacing: 4) {
                Label("Works with your existing plan.", systemImage: "checkmark")
                Label("Your files stay on this Mac.", systemImage: "lock")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    private func appCard(_ app: AIApp) -> some View {
        let configured = model.isConfigured(app)
        let installed = model.isInstalled(app)
        return Button {
            model.connect(app)
            if installed { justConnected = app }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: app == .claude ? "sparkle" : "circle.hexagongrid")
                    .font(.system(size: 28))
                    .foregroundStyle(app == .claude ? Color.orange : Color.primary)
                Text(app.title).font(.headline)
                Text(!installed ? "Get \(app.title)" : configured ? "Connected ✓" : "Connect")
                    .font(.caption)
                    .foregroundStyle(configured ? .green : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .card(padding: 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(installed ? "Connect \(app.title)" : "Download \(app.title)")
    }
}
