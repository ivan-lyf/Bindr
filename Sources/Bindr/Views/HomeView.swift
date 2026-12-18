import SwiftUI
import BindrCore

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""
    @State private var hits: [SearchHit] = []
    @State private var searching = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if searching && !query.isEmpty {
                        searchResults
                    } else if model.courses.isEmpty {
                        emptyState
                    } else {
                        if let card = model.continueCard { todayCard(card) }
                        coursesList
                    }
                }
                .padding(14)
            }
            FooterStatus()
        }
        .onChange(of: query) { _, q in hits = model.search(q) }
    }

    /// "Bindr" with search and settings; ⌘F turns it into the search field, Esc turns it back.
    private var header: some View {
        HStack(spacing: 10) {
            if searching {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search your notes", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onExitCommand(perform: closeSearch)
                Button("Done", action: closeSearch).buttonStyle(.borderless)
            } else {
                Text("Bindr").font(.headline)
                Spacer()
                Button(action: openSearch) { Image(systemName: "magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help("Search your notes (⌘F)")
                    .accessibilityLabel("Search")
                Button { model.openSettings(nil) } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless)
                    .help("Settings (⌘,)")
                    .accessibilityLabel("Settings")
            }
            // Hidden shortcuts
            Button("", action: openSearch).keyboardShortcut("f", modifiers: .command).hidden().frame(width: 0)
            Button("") { model.openSettings(nil) }.keyboardShortcut(",", modifiers: .command).hidden().frame(width: 0)
            Button("") { model.push(.newCourse) }.keyboardShortcut("n", modifiers: .command).hidden().frame(width: 0)
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
    }

    private func openSearch() {
        searching = true
        DispatchQueue.main.async { searchFocused = true }
    }

    private func closeSearch() {
        query = ""
        searching = false
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ContentUnavailableView {
                Label("No courses yet", systemImage: "books.vertical")
            } description: {
                Text("Make a course, then drop your slides, PDFs and notes on the menu bar icon.")
            }
            Button("New Course") { model.push(.newCourse) }
                .actionButtonStyle(prominent: true)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    /// The course to study now, what's waiting in it, and one Study button.
    private func todayCard(_ card: CourseCard) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: "Today")
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    CourseIcon(course: card.course, size: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(card.course.name).font(.headline).lineLimit(1)
                        Text(card.summaryLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                if !card.review.isEmpty {
                    ReviewList(items: Array(card.review.prefix(3)), more: card.review.count - 3)
                }
                StudyButton(course: card.course, prominent: true, fullWidth: true)
            }
            .card(tint: .course(card.course.color))
            .contentShape(Rectangle())
            .onTapGesture { model.push(.course(card.course.slug)) }
        }
    }

    private var coursesList: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: "Courses")
            VStack(spacing: 0) {
                ForEach(model.courses) { card in
                    Button { model.push(.course(card.course.slug)) } label: {
                        HStack(spacing: 10) {
                            CourseIcon(course: card.course, size: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(card.course.name).lineLimit(1)
                                Text(card.fileCount == 0 ? "No files yet" : "\(card.fileCount) file\(card.fileCount == 1 ? "" : "s")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !card.review.isEmpty {
                                Text("\(card.review.count) to review").font(.caption).foregroundStyle(.orange)
                            } else if card.topicCount > 0 && card.fraction > 0 {
                                Text("\(Int((card.fraction * 100).rounded()))%")
                                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu { CourseMenuItems(course: card.course, includeOpen: true) }
                    if card.id != model.courses.last?.id { Divider().padding(.leading, 48) }
                }
            }
            .card(padding: 2)
            Button { model.push(.newCourse) } label: { Label("New Course", systemImage: "plus") }
                .buttonStyle(.borderless)
                .padding(.leading, 4)
                .padding(.top, 2)
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        if hits.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "Found in your notes")
                ForEach(hits, id: \.ref) { hit in
                    Button { model.open(hit) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                if let c = model.card(hit.course)?.course { CourseIcon(course: c, size: 16) }
                                Text(hit.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                if let page = hit.ref.split(separator: "#").last, hit.ref.contains("#") {
                                    Text(page.replacingOccurrences(of: "p", with: "p. ")).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            if !hit.heading.isEmpty { Text(hit.heading).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            Text(attributed(hit.snippet)).font(.caption).lineLimit(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card(padding: 10)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Snippets mark matches with **…**; render them bold.
    private func attributed(_ snippet: String) -> AttributedString {
        (try? AttributedString(markdown: snippet)) ?? AttributedString(snippet)
    }
}

/// The bottom bar: conversion progress, or the AI connection status.
struct FooterStatus: View {
    @EnvironmentObject var model: AppModel

    /// Shown while files convert, when one failed or just finished, or until the AI is connected.
    private var visible: Bool {
        !model.jobs.isEmpty || !AIApp.allCases.contains { model.isConfigured($0) }
    }

    var body: some View {
        if visible { bar }
    }

    private var bar: some View {
        Group {
            if let job = model.jobs.first(where: { $0.state == .converting }) ?? model.jobs.first(where: { $0.state == .waiting }) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Converting “\(job.fileName)”").lineLimit(1).truncationMode(.middle)
                    Spacer()
                    let waiting = model.jobs.filter { $0.state == .waiting }.count
                    if waiting > 0 && job.state == .converting { Text("+\(waiting)").foregroundStyle(.secondary) }
                    Text("\(Int(job.progress * 100))%").monospacedDigit().foregroundStyle(.secondary)
                }
            } else if let failed = model.jobs.first(where: { $0.state == .failed }) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("“\(failed.fileName)”: \(failed.error ?? "failed")").lineLimit(2).truncationMode(.middle)
                    Spacer()
                    Button("Retry") { model.retry(failed) }.buttonStyle(.borderless)
                    Button { model.dismissJob(failed) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Dismiss")
                }
            } else if let done = model.jobs.first(where: { $0.state == .done }) {
                Label("“\(done.fileName)” is ready to study", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if !AIApp.allCases.contains(where: { model.isConfigured($0) }) {
                ConnectionSummary()
            }
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .frame(height: 40)
        .overlay(alignment: .top) { Divider() }
    }
}

struct ConnectionSummary: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let connected = AIApp.allCases.filter { model.isConfigured($0) }
        HStack(spacing: 6) {
            if let app = connected.max(by: { (model.lastUsed($0) ?? .distantPast) < (model.lastUsed($1) ?? .distantPast) }) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                if let used = model.lastUsed(app) {
                    Text("Connected to \(app.title) · last used \(used.relativeDescription)").lineLimit(1)
                } else {
                    Text("Connected to \(app.title) · restart it to finish").lineLimit(1)
                }
                Spacer()
            } else {
                Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                Text("Connect your AI to start studying")
                Spacer()
                Button("Connect") { model.push(.connect) }.buttonStyle(.borderless)
            }
        }
        .foregroundStyle(.secondary)
    }
}

/// The one Study button. Bindr picks what to do (mistakes, then what's due, then new material);
/// the specific ways to study are on right-click.
struct StudyButton: View {
    @EnvironmentObject var model: AppModel
    var course: Course
    var section: CourseSection?
    var prominent = false
    var fullWidth = false

    var body: some View {
        Button { model.study(.study, course: course, section: section) } label: {
            Label("Study", systemImage: "graduationcap")
                .frame(maxWidth: fullWidth ? .infinity : nil)
        }
        .actionButtonStyle(prominent: prominent)
        .controlSize(prominent ? .large : .small)
        .contextMenu { StudyModeItems(course: course, section: section) }
        .help("Study with \(model.studyApp?.title ?? "your AI"). Right-click for other ways to study.")
    }
}

/// Quiz, flashcards, weak spots, exam plan, explain: for right-click menus.
struct StudyModeItems: View {
    @EnvironmentObject var model: AppModel
    var course: Course
    var section: CourseSection?

    var body: some View {
        ForEach(StudyAction.modes) { action in
            Button { model.study(action, course: course, section: section) } label: {
                Label(action.title, systemImage: action.symbol)
            }
        }
    }
}

/// One menu for a course, used by its ⋯ button and by right-clicking it, so both always match.
struct CourseMenuItems: View {
    @EnvironmentObject var model: AppModel
    let course: Course
    var includeOpen: Bool

    var body: some View {
        if includeOpen {
            Button("Open") { model.push(.course(course.slug)) }
        }
        Button("Study") { model.study(.study, course: course) }
        Menu("Study Another Way") { StudyModeItems(course: course) }
        Button("Add Files…") { model.chooseFiles(course: course.slug) }
        Divider()
        Button("Edit Course…") { model.push(.editCourse(course.slug)) }
        Button("Show in Finder") { NSWorkspace.shared.open(model.library.courseDir(course.slug)) }
    }
}
