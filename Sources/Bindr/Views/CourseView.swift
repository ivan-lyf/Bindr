import SwiftUI
import UniformTypeIdentifiers
import BindrCore

struct CourseView: View {
    @EnvironmentObject var model: AppModel
    let slug: String
    @State private var newSection = ""
    @State private var addingSection = false
    @State private var confirmDelete: StudyMaterial?
    @State private var dropTargeted = false
    @State private var renaming: CourseSection?
    @State private var renameText = ""
    /// The highlighted note: follows the pointer like a menu, and the arrow keys.
    @State private var selected: String?
    @FocusState private var listFocused: Bool

    var body: some View {
        if let card = model.card(slug) {
            content(card)
        } else {
            VStack {
                ScreenHeader(title: "Course", back: model.pop)
                ContentUnavailableView("This course is gone", systemImage: "questionmark.folder")
            }
        }
    }

    private func content(_ card: CourseCard) -> some View {
        let course = card.course
        return VStack(spacing: 0) {
            ScreenHeader(title: course.name, back: model.pop, course: course) {
                Menu {
                    CourseMenuItems(course: course, includeOpen: false)
                    Button("New Section…") { newSection = ""; addingSection = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Course options")
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    overview(card)
                    ForEach(card.sections) { sectionCard in
                        sectionView(sectionCard, course: course)
                    }
                    if card.fileCount == 0 { dropHint }
                }
                .padding(14)
            }
            .focusable()
            .focused($listFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.upArrow, .downArrow, .return, .space, .delete, .deleteForward]) { press in
                handleKey(press.key, materials: card.sections.flatMap(\.materials))
            }
            .onAppear { listFocused = true }
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                loadURLs(providers) { urls in model.receive(urls, course: slug) }
                return true
            }
        }
        .alert("Remove “\(confirmDelete?.title ?? "")”?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Move to Trash", role: .destructive) { if let m = confirmDelete { model.deleteMaterial(m) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The notes and the original file go to the Trash. Your study progress is kept.")
        }
        .alert("New section", isPresented: $addingSection) {
            TextField("e.g. Week 3: Sorting", text: $newSection)
            Button("Add", action: addSection)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Optional. Bindr files new material by week on its own.")
        }
        .alert("Rename section", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") { if let s = renaming { model.renameSection(s, to: renameText) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// ↑↓ move the highlight, Return opens, Space previews with Quick Look, ⌫ removes.
    private func handleKey(_ key: KeyEquivalent, materials: [StudyMaterial]) -> KeyPress.Result {
        guard !materials.isEmpty else { return .ignored }
        let index = materials.firstIndex { $0.id == selected }
        switch key {
        case .downArrow:
            selected = materials[min((index ?? -1) + 1, materials.count - 1)].id
        case .upArrow:
            selected = materials[max((index ?? materials.count) - 1, 0)].id
        case .return:
            guard let index else { return .ignored }
            model.openOriginal(materials[index])
        case .space:
            guard let index else { return .ignored }
            model.quickLook(materials[index])
        case .delete, .deleteForward:
            guard let index else { return .ignored }
            confirmDelete = materials[index]
        default:
            return .ignored
        }
        return .handled
    }

    /// One line of numbers, what's waiting, and the Study button.
    private func overview(_ card: CourseCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 10) {
                Text(card.summaryLine).font(.subheadline).foregroundStyle(.secondary)
                if !card.review.isEmpty {
                    ReviewList(items: Array(card.review.prefix(4)), more: card.review.count - 4)
                }
                StudyButton(course: card.course, prominent: true, fullWidth: true)
                    .disabled(card.fileCount == 0)
            }
            .card()
            if let summary = card.lastSummary {
                Text(lastSession(card, summary))
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func lastSession(_ card: CourseCard, _ summary: String) -> String {
        if let when = card.lastActivity { return "Last session, \(when.relativeDescription): \(summary)" }
        return "Last session: \(summary)"
    }

    private func sectionView(_ sectionCard: SectionCard, course: Course) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionLabel(text: sectionCard.section.name)
                Spacer()
                Button { model.chooseFiles(course: slug, section: sectionCard.section.slug) } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .revealedOnHover()
                .help("Add files to \(sectionCard.section.name)")
                .accessibilityLabel("Add files to \(sectionCard.section.name)")
                Button { model.study(.study, course: course, section: sectionCard.section) } label: {
                    Image(systemName: "graduationcap")
                }
                .buttonStyle(.borderless)
                .revealedOnHover()
                .help("Study \(sectionCard.section.name)")
                .accessibilityLabel("Study \(sectionCard.section.name)")
                .disabled(sectionCard.materials.isEmpty)
            }
            .modifier(HoverReveal())
            .contextMenu {
                Button("Add Files…") { model.chooseFiles(course: slug, section: sectionCard.section.slug) }
                Button("Study This Section") { model.study(.study, course: course, section: sectionCard.section) }
                    .disabled(sectionCard.materials.isEmpty)
                Menu("Study Another Way") { StudyModeItems(course: course, section: sectionCard.section) }
                    .disabled(sectionCard.materials.isEmpty)
                Divider()
                Button("Rename…") { renameText = sectionCard.section.name; renaming = sectionCard.section }
            }
            VStack(spacing: 0) {
                if sectionCard.materials.isEmpty {
                    Text("Drop files here").font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                ForEach(sectionCard.materials) { m in
                    materialRow(m)
                    if m.id != sectionCard.materials.last?.id { Divider().padding(.leading, 38) }
                }
            }
            .card(padding: 2)
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                loadURLs(providers) { urls in model.receive(urls, course: slug, section: sectionCard.section.slug) }
                return true
            }
        }
    }

    private func materialRow(_ m: StudyMaterial) -> some View {
        Button { model.openOriginal(m) } label: {
            HStack(spacing: 8) {
                MaterialIcon(type: m.type, source: m.source)
                VStack(alignment: .leading, spacing: 1) {
                    Text(m.title).lineLimit(1)
                    Text(detail(m)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(selected == m.id ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .padding(2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { selected = m.id } }
        .help("Open the original file · Space to preview")
        .contextMenu {
            Button("Open Original") { model.openOriginal(m) }
            Button("Quick Look") { model.quickLook(m) }
            Button("Show in Finder") { model.reveal(m) }
            Divider()
            Button("Version History…") { model.push(.history(m)) }
            Divider()
            Button("Remove…", role: .destructive) { confirmDelete = m }
        }
    }

    private func detail(_ m: StudyMaterial) -> String {
        var parts: [String] = []
        if let n = model.card(slug)?.topicsPerFile[m.path], n > 0 { parts.append("\(n) topic\(n == 1 ? "" : "s")") }
        if let p = m.pages, m.type != "image" { parts.append("\(p) \(m.type == "slides" ? "slides" : p == 1 ? "page" : "pages")") }
        if parts.isEmpty { parts.append(m.type == "image" ? "photo" : m.type) }
        return parts.joined(separator: " · ")
    }

    private func addSection() {
        guard !newSection.trimmingCharacters(in: .whitespaces).isEmpty,
              model.createSection(slug, name: newSection) != nil else { return }
        newSection = ""
        addingSection = false
    }

    private var dropHint: some View {
        VStack(spacing: 8) {
            Image(systemName: "arrow.down.doc").font(.largeTitle).foregroundStyle(.secondary)
            Text("Drop slides, PDFs, Word files or photos here,\nor on the menu bar icon.")
                .multilineTextAlignment(.center).font(.callout).foregroundStyle(.secondary)
            Button("Add Files…") { model.chooseFiles(course: slug) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }
}

/// Reads file URLs from drag-and-drop item providers.
func loadURLs(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
    let group = DispatchGroup()
    final class Collector: @unchecked Sendable {
        let lock = NSLock()
        var urls: [URL] = []
        func add(_ url: URL) { lock.lock(); urls.append(url); lock.unlock() }
    }
    let collector = Collector()
    for provider in providers where provider.canLoadObject(ofClass: URL.self) {
        group.enter()
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            if let url, url.isFileURL { collector.add(url) }
            group.leave()
        }
    }
    group.notify(queue: .main) {
        let urls = collector.urls
        MainActor.assumeIsolated { completion(urls) }
    }
}

/// Topics waiting for review: missed ones (red) first, then due ones (orange).
struct ReviewList: View {
    let items: [ReviewItem]
    var more = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in
                HStack(spacing: 8) {
                    Circle().fill(item.isMistake ? Color.red : Color.orange).frame(width: 6, height: 6)
                    Text(item.title).lineLimit(1)
                    Spacer()
                    Text(item.isMistake ? "missed last time" : "due").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 5)
                if item.id != items.last?.id { Divider().padding(.leading, 14) }
            }
            if more > 0 {
                Text("and \(more) more").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Shows a row's small buttons only while the pointer is over the row. Put `HoverReveal` on the
/// row and `.revealedOnHover()` on the buttons.
struct HoverReveal: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering = $0 }
            .environment(\.hoverRevealed, hovering)
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct HoverRevealedKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    var hoverRevealed: Bool {
        get { self[HoverRevealedKey.self] }
        set { self[HoverRevealedKey.self] = newValue }
    }
}

private struct RevealedOnHover: ViewModifier {
    @Environment(\.hoverRevealed) private var shown
    func body(content: Content) -> some View { content.opacity(shown ? 1 : 0) }
}

extension View {
    func revealedOnHover() -> some View { modifier(RevealedOnHover()) }
}
