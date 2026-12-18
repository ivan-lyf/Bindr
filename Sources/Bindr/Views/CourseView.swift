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
                    addSectionRow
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

    private func overview(_ card: CourseCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                StatTile(value: card.topicCount == 0 ? "–" : "\(Int((card.fraction * 100).rounded()))%", label: "mastered")
                StatTile(value: "\(card.review.count)", label: card.review.count == 1 ? "to review" : "to review")
                if let days = card.course.daysToExam(), days >= 0 {
                    StatTile(value: days == 0 ? "Today" : "\(days) d", label: "to the exam", tint: days <= 7 ? .orange : nil)
                } else {
                    StatTile(value: "\(card.topicCount)", label: card.topicCount == 1 ? "topic" : "topics")
                }
            }
            reviewCard(card)
            if let summary = card.lastSummary {
                Text(lastSession(card, summary))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private func lastSession(_ card: CourseCard, _ summary: String) -> String {
        if let when = card.lastActivity { return "Last session, \(when.relativeDescription): \(summary)" }
        return "Last session: \(summary)"
    }

    @ViewBuilder
    private func reviewCard(_ card: CourseCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(card.review.isEmpty ? "Nothing due today" : "Due today").font(.subheadline.weight(.semibold))
                Spacer()
                if card.review.isEmpty {
                    StudyMenu(course: card.course, section: nil).disabled(card.fileCount == 0)
                } else {
                    Button(card.openMistakes > 0 ? "Review" : "Quiz Me") {
                        model.study(card.openMistakes > 0 ? .weakSpots : .quiz, course: card.course)
                    }
                    .actionButtonStyle(prominent: true)
                    .controlSize(.small)
                }
            }
            .padding(.bottom, card.review.isEmpty ? 0 : 6)
            ForEach(card.review.prefix(4)) { item in
                Divider()
                HStack(spacing: 8) {
                    Circle().fill(item.isMistake ? Color.red : Color.orange).frame(width: 6, height: 6)
                    Text(item.title).lineLimit(1)
                    Spacer()
                    Text(item.isMistake ? "missed last time" : "review").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
            if card.review.count > 4 {
                Divider()
                Text("and \(card.review.count - 4) more").font(.caption).foregroundStyle(.secondary).padding(.top, 6)
            }
        }
        .card()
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
                .help("Add files to \(sectionCard.section.name)")
                .accessibilityLabel("Add files to \(sectionCard.section.name)")
                Menu {
                    ForEach(StudyAction.allCases) { action in
                        Button(action.title) { model.study(action, course: course, section: sectionCard.section) }
                    }
                    Divider()
                    Button("Rename…") { renameText = sectionCard.section.name; renaming = sectionCard.section }
                } label: {
                    Image(systemName: "graduationcap")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Study \(sectionCard.section.name)")
                .disabled(sectionCard.materials.isEmpty)
            }
            .contextMenu {
                Button("Add Files…") { model.chooseFiles(course: slug, section: sectionCard.section.slug) }
                Menu("Study") {
                    ForEach(StudyAction.allCases) { action in
                        Button(action.title) { model.study(action, course: course, section: sectionCard.section) }
                    }
                }
                .disabled(sectionCard.materials.isEmpty)
                Divider()
                Button("Rename…") { renameText = sectionCard.section.name; renaming = sectionCard.section }
            }
            VStack(spacing: 0) {
                if sectionCard.materials.isEmpty {
                    Text("Drop files here or click +").font(.caption).foregroundStyle(.secondary)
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

    private var addSectionRow: some View {
        Group {
            if addingSection {
                HStack {
                    TextField("Section name, e.g. Week 3: Sorting", text: $newSection)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addSection)
                    Button("Add", action: addSection).disabled(newSection.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Cancel") { addingSection = false; newSection = "" }
                }
            } else {
                Button { addingSection = true } label: { Label("New Section", systemImage: "plus") }
                    .buttonStyle(.borderless)
            }
        }
    }

    private func addSection() {
        guard model.createSection(slug, name: newSection) != nil else { return }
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

/// A small number with a label, for the course overview.
struct StatTile: View {
    var value: String
    var label: String
    var tint: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(tint ?? .primary)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 10)
        .accessibilityElement(children: .combine)
    }
}
