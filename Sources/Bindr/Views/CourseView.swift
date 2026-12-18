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
            ScreenHeader(title: "\(course.emoji) \(course.name)", back: model.pop) {
                Menu {
                    Button("Add Files…") { model.chooseFiles(course: slug) }
                    Button("Edit Course…") { model.push(.editCourse(slug)) }
                    Button("Show in Finder") { NSWorkspace.shared.open(model.library.courseDir(slug)) }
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

    private func overview(_ card: CourseCard) -> some View {
        HStack(alignment: .center, spacing: 14) {
            ProgressRing(fraction: card.fraction, tint: .course(card.course.color), lineWidth: 6, size: 64, showsLabel: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.dueToday == 0 ? "Nothing due today" : "\(card.dueToday) topic\(card.dueToday == 1 ? "" : "s") due today")
                    .font(.subheadline.weight(.semibold))
                if card.openMistakes > 0 {
                    Text("\(card.openMistakes) mistake\(card.openMistakes == 1 ? "" : "s") to review").font(.caption).foregroundStyle(.secondary)
                }
                if let days = card.course.daysToExam(), days >= 0 {
                    Label(days == 0 ? "Exam today" : "Exam in \(days) day\(days == 1 ? "" : "s")", systemImage: "calendar")
                        .font(.caption).foregroundStyle(days <= 7 ? .orange : .secondary)
                }
                StudyMenu(course: card.course, section: nil, prominent: true)
                    .padding(.top, 2)
                    .disabled(card.fileCount == 0)
            }
            Spacer(minLength: 0)
        }
        .card(tint: .course(card.course.color))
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open the original file")
        .contextMenu {
            Button("Open Original") { model.openOriginal(m) }
            Button("Show in Finder") { model.reveal(m) }
            Divider()
            Button("Remove…", role: .destructive) { confirmDelete = m }
        }
    }

    private func detail(_ m: StudyMaterial) -> String {
        var parts = [m.type == "document" ? "document" : m.type]
        if let p = m.pages, m.type != "image" { parts.append("\(p) \(m.type == "slides" ? "slides" : "pages")") }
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
