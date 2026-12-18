import SwiftUI
import BindrCore

/// "Restore an earlier version" for one note: a timeline of saved versions (who changed it, how
/// much), a preview or the changes, Quick Look (Space) and Restore.
struct HistoryView: View {
    @EnvironmentObject var model: AppModel
    let material: StudyMaterial
    @State private var versions: [FileVersion] = []
    @State private var changes: [String: LineChange] = [:]
    @State private var current: String?
    @State private var selected: FileVersion?
    @State private var text = ""
    @State private var currentText = ""
    @State private var showChanges = false
    @State private var loading = true
    @State private var confirmRestore = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: material.title, back: model.pop)
            Divider()
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if versions.count <= 1 {
                ContentUnavailableView {
                    Label("No earlier versions yet", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text("Bindr saves a version of “\(material.title)” whenever it changes.")
                }
            } else {
                content
            }
        }
        .task { await load() }
        .alert("Restore this version?", isPresented: $confirmRestore) {
            Button("Restore") { Task { await restore() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current version is saved too, and ⌘Z puts it back.")
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(versions.enumerated()), id: \.element.id) { index, version in
                        row(version, isLast: index == versions.count - 1)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .frame(maxHeight: 210)
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.upArrow, .downArrow, .space]) { press in handleKey(press.key) }
            .onAppear { focused = true }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Picker("Show", selection: $showChanges) {
                    Text("Preview").tag(false)
                    Text("Changes").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                ScrollView {
                    Group {
                        if showChanges {
                            ChangesText(old: text, new: currentText)
                        } else {
                            PreviewText(markdown: text)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                }
                .card(padding: 0)
            }
            .padding(12)
            Divider()
            HStack(spacing: 8) {
                Text("Space to preview").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quick Look") { Task { await quickLook() } }
                    .disabled(selected == nil)
                Button("Restore") { confirmRestore = true }
                    .actionButtonStyle(prominent: true)
                    .disabled(selected == nil || selected?.blob == current)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    private func row(_ version: FileVersion, isLast: Bool) -> some View {
        let isCurrent = version.blob == current
        let isSelected = selected == version
        return Button { select(version) } label: {
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 0) {
                    Circle()
                        .fill(isCurrent ? Color.accentColor : Color.secondary.opacity(0.6))
                        .frame(width: 9, height: 9)
                        .padding(.top, 5)
                    if !isLast {
                        Rectangle().fill(Color.secondary.opacity(0.25)).frame(width: 1.5).frame(maxHeight: .infinity)
                    }
                }
                .frame(width: 12)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(isCurrent ? "Now" : version.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.callout.weight(.semibold))
                        Text(isLast && version.message == "Saved changes" ? "Bindr" : Self.who(version.message))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(isLast && version.message == "Saved changes" ? "First saved version" : Self.what(version.message))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let change = changes[version.id] {
                        HStack(spacing: 6) {
                            if change.added > 0 { Text("+\(change.added) line\(change.added == 1 ? "" : "s")").foregroundStyle(.green) }
                            if change.removed > 0 { Text("−\(change.removed) line\(change.removed == 1 ? "" : "s")").foregroundStyle(.red) }
                        }
                        .font(.caption2.monospacedDigit())
                    }
                }
                .padding(.bottom, 10)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.top, 4)
            .background(isSelected ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(version.date.formatted(date: .complete, time: .shortened))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Who made a change, from the snapshot's message.
    static func who(_ message: String) -> String {
        if message.hasPrefix("Added") { return "Bindr" }
        if message.hasPrefix("Restored") || message.hasPrefix("Before restoring") || message.hasPrefix("Undid") || message.hasPrefix("Put back") { return "You" }
        return "Outside Bindr"
    }

    static func what(_ message: String) -> String {
        if message.hasPrefix("Added") { return "Converted from the original" }
        if message == "Saved changes" { return "Edited" }
        return message
    }

    private func handleKey(_ key: KeyEquivalent) -> KeyPress.Result {
        let index = versions.firstIndex { $0 == selected }
        switch key {
        case .downArrow: select(versions[min((index ?? -1) + 1, versions.count - 1)])
        case .upArrow: select(versions[max((index ?? versions.count) - 1, 0)])
        case .space: Task { await quickLook() }
        default: return .ignored
        }
        return .handled
    }

    private func load() async {
        let result = await model.versions(of: material)
        versions = result.versions
        changes = result.changes
        current = result.current
        if let currentVersion = versions.first(where: { $0.blob == current }) {
            currentText = await model.preview(currentVersion)
        }
        loading = false
        if let first = versions.first(where: { $0.blob != current }) ?? versions.first { select(first) }
    }

    private func select(_ version: FileVersion) {
        selected = version
        Task { text = await model.preview(version) }
    }

    private func quickLook() async {
        guard let selected, let url = await model.previewFile(selected, of: material) else { return }
        QuickLook.shared.toggle(url)
    }

    private func restore() async {
        guard let selected else { return }
        if await model.restore(material, to: selected) {
            loading = true
            await load()
        }
    }
}

/// What restoring would change: lines only in the selected version (green) and only in the current one (red).
struct ChangesText: View {
    let old: String
    let new: String

    var body: some View {
        let oldLines = Self.lines(old), newLines = Self.lines(new)
        let diff = oldLines.difference(from: newLines)
        let added = diff.insertions.compactMap { if case let .insert(_, line, _) = $0 { return line } else { return nil } }
        let removed = diff.removals.compactMap { if case let .remove(_, line, _) = $0 { return line } else { return nil } }
        VStack(alignment: .leading, spacing: 4) {
            if added.isEmpty && removed.isEmpty {
                Text("Same as the current version.").foregroundStyle(.secondary)
            }
            ForEach(Array(removed.prefix(40).enumerated()), id: \.offset) { _, line in
                Text(line).strikethrough().foregroundStyle(.red)
            }
            ForEach(Array(added.prefix(40).enumerated()), id: \.offset) { _, line in
                Text(line).foregroundStyle(.green)
            }
        }
        .font(.callout)
        .textSelection(.enabled)
    }

    /// Readable lines only: no front matter, page markers or blank lines.
    static func lines(_ markdown: String) -> [String] {
        FrontMatter.split(markdown).body.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("<!--") }
            .map { $0.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces) }
    }
}

/// A light, readable rendering of a note for previews: no front matter, comments or raw syntax.
struct PreviewText: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if line.heading {
                    Text(line.text).font(.callout.weight(.semibold)).padding(.top, 4)
                } else {
                    Text(Self.inline(line.text)).font(.callout).foregroundStyle(.secondary)
                }
            }
            if markdown.isEmpty { Text("Empty").foregroundStyle(.tertiary) }
        }
        .textSelection(.enabled)
    }

    private var lines: [(text: String, heading: Bool)] {
        let body = FrontMatter.split(markdown).body
        var out: [(String, Bool)] = []
        for raw in body.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("<!--") || line.hasPrefix("![") || line.hasPrefix("|---") { continue }
            if line.hasPrefix("#") {
                out.append((line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces), true))
            } else {
                out.append((line, false))
            }
            if out.count >= 80 { break }
        }
        return out
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}
