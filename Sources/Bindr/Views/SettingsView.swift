import SwiftUI
import BindrCore

struct SettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Settings", back: model.pop)
            Divider()
            Form {
                Section("How I learn") {
                    LearningStylePicker(style: $model.prefs.style)
                    Toggle(isOn: $model.prefs.honestyGuard) {
                        Text("Hints, not answers")
                        Text("On homework, the AI guides you instead of solving it.")
                    }
                    Toggle(isOn: $model.prefs.onlyMyMaterial) {
                        Text("Only use my material")
                        Text("The AI says so when your notes don't cover something.")
                    }
                    Toggle("Show where answers come from", isOn: $model.prefs.citeSources)
                    Toggle("Sum up at the end of each session", isOn: $model.prefs.sessionWrapup)
                    Stepper("Quiz length: \(model.prefs.quiz.length) questions", value: $model.prefs.quiz.length, in: 3...20)
                    Picker("Language", selection: $model.prefs.language) {
                        ForEach(Self.languages, id: \.self) { code in
                            Text(Locale.current.localizedString(forLanguageCode: code)?.capitalized ?? code).tag(code)
                        }
                    }
                }

                Section("Connections") {
                    ForEach(AIApp.allCases) { app in
                        ConnectionRow(app: app)
                    }
                }

                Section("General") {
                    Toggle("Open Bindr at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                        .disabled(!model.isBundledApp)
                    LabeledContent("Open Bindr from anywhere") { Text("⌥⌘B").monospaced() }
                    LabeledContent("Library") {
                        Button(model.library.root.abbreviatingWithTildeInPath) { NSWorkspace.shared.open(model.library.root) }
                            .buttonStyle(.link)
                            .help("Show in Finder")
                    }
                }

                Section {
                    HStack {
                        Text("Bindr \(BindrInfo.version)").foregroundStyle(.secondary)
                        Spacer()
                        Button("Quit Bindr") { NSApp.terminate(nil) }
                            .keyboardShortcut("q", modifiers: .command)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .onChange(of: model.prefs) { _, _ in model.savePreferences() }
    }

    static let languages = ["en", "es", "fr", "de", "it", "pt", "nl", "zh", "ja", "ko", "ar", "hi", "ru", "tr", "pl", "sv", "vi"]
}

struct LearningStylePicker: View {
    @Binding var style: Preferences.Style

    var body: some View {
        Picker("Teaching style", selection: $style) {
            ForEach(Preferences.Style.allCases) { s in
                Label(s.title, systemImage: s.symbol).tag(s)
            }
        }
        Text(style.summary).font(.caption).foregroundStyle(.secondary)
    }
}

struct ConnectionRow: View {
    @EnvironmentObject var model: AppModel
    let app: AIApp

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(app.title)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !model.isInstalled(app) {
                Button("Get \(app.title)") { NSWorkspace.shared.open(app.downloadURL) }
            } else if model.isConfigured(app) {
                if model.lastUsed(app) == nil {
                    Button("Restart \(app.title)") { model.restart(app) }
                }
                Button("Fix it") { model.connect(app) }
                    .help("Set up the connection again")
            } else {
                Button("Connect") { model.connect(app) }
            }
        }
    }

    private var status: String {
        if !model.isInstalled(app) { return "Not installed" }
        guard model.isConfigured(app) else { return "Not connected" }
        if let used = model.lastUsed(app) { return "✓ Connected · last used \(used.relativeDescription)" }
        return "Connected · restart \(app.title) to finish"
    }
}

extension URL {
    var abbreviatingWithTildeInPath: String { (path as NSString).abbreviatingWithTildeInPath }
}
