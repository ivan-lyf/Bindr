import SwiftUI
import BindrCore

/// Settings live in a standard Mac settings window (⌘,) with toolbar tabs; see `SettingsWindowController`.
struct LearningSettings: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("showAdvancedLearning") private var advanced = false

    var body: some View {
        Form {
            Section {
                LearningStylePicker(style: $model.prefs.style)
                Toggle(isOn: $model.prefs.honestyGuard) {
                    Text("Hints, not answers")
                    Text("On homework, your AI guides you instead of solving it.")
                }
            }
            Section {
                DisclosureGroup("Advanced", isExpanded: $advanced) {
                    Toggle(isOn: $model.prefs.onlyMyMaterial) {
                        Text("Only use my material")
                        Text("Your AI says so when your notes don't cover something.")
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
            }
        }
        .settingsPane()
        .onChange(of: model.prefs) { _, _ in model.savePreferences() }
    }

    static let languages = ["en", "es", "fr", "de", "it", "pt", "nl", "zh", "ja", "ko", "ar", "hi", "ru", "tr", "pl", "sv", "vi"]
}

struct ConnectionsSettings: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section {
                ForEach(AIApp.allCases) { app in
                    ConnectionRow(app: app)
                }
            } footer: {
                Text("Bindr lets your AI read your notes and keep track of your progress. Your files stay on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .settingsPane()
    }
}

struct GeneralSettings: View {
    @EnvironmentObject var model: AppModel
    @AppStorage(Glass.key) private var glass = true

    var body: some View {
        Form {
            Section {
                Toggle("Open Bindr at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                    .disabled(!model.isBundledApp)
                LabeledContent("Open Bindr from anywhere") { Text("⌥⌘B").monospaced() }
            }
            if Glass.isAvailable {
                Section {
                    Toggle("Liquid Glass", isOn: $glass)
                } footer: {
                    Text("See-through glass for Bindr's window, cards and buttons. Turn it off for a solid, classic look.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent("Library") {
                    Button(model.library.root.abbreviatingWithTildeInPath) { NSWorkspace.shared.open(model.library.root) }
                        .buttonStyle(.link)
                        .help("Show in Finder")
                }
                LabeledContent("Version history") {
                    Text("Kept on this Mac").foregroundStyle(.secondary)
                }
            }
            Section {
                HStack {
                    Text("Bindr \(BindrInfo.version)").foregroundStyle(.secondary)
                    Spacer()
                    Button("Quit Bindr") { NSApp.terminate(nil) }
                }
            }
        }
        .settingsPane()
    }
}

private extension View {
    /// A fixed-width grouped form that sizes the window to fit, like Apple's own settings panes.
    func settingsPane() -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 460)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct LearningStylePicker: View {
    @Binding var style: Preferences.Style

    var body: some View {
        Picker("Teaching style", selection: $style) {
            ForEach(Preferences.Style.allCases) { s in
                Text(s.title).tag(s)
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
