import SwiftUI
import BindrCore

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""
    @State private var hits: [SearchHit] = []
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !query.isEmpty {
                        searchResults
                    } else if model.courses.isEmpty {
                        emptyState
                    } else {
                        if let card = model.continueCard { continueCard(card) }
                        coursesList
                    }
                }
                .padding(14)
            }
            Divider()
            FooterStatus()
        }
        .onChange(of: query) { _, q in hits = model.search(q) }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search notes…", text: $query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Clear search")
            }
            Button { model.openSettings(nil) } label: { Image(systemName: "gearshape") }
                .buttonStyle(.borderless)
                .keyboardShortcut(",", modifiers: .command)
                .help("Settings (⌘,)")
                .accessibilityLabel("Settings")
            // Hidden shortcuts
            Button("") { searchFocused = true }.keyboardShortcut("f", modifiers: .command).hidden().frame(width: 0)
            Button("") { model.push(.newCourse) }.keyboardShortcut("n", modifiers: .command).hidden().frame(width: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ContentUnavailableView {
                Label("No courses yet", systemImage: "books.vertical")
            } description: {
                Text("Make a course, then drop your slides, PDFs and notes on the menu bar icon.")
            }
            Button("New Course") { model.push(.newCourse) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    private func continueCard(_ card: CourseCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Continue")
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    CourseIcon(course: card.course, size: 22)
                    Text(card.course.name)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    ProgressRing(fraction: card.fraction, tint: .course(card.course.color))
                }
                Text(summary(card)).font(.subheadline).foregroundStyle(.secondary)
                if let last = card.lastSummary {
                    Text("Last time: \(last)").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                StudyMenu(course: card.course, section: nil, prominent: true)
            }
            .card(tint: .course(card.course.color))
            .contentShape(Rectangle())
            .onTapGesture { model.push(.course(card.course.slug)) }
        }
    }

    private func summary(_ card: CourseCard) -> String {
        var parts: [String] = []
        parts.append(card.dueToday == 0 ? "Nothing due" : "\(card.dueToday) topic\(card.dueToday == 1 ? "" : "s") due")
        if card.openMistakes > 0 { parts.append("\(card.openMistakes) to review") }
        if let days = card.course.daysToExam(), days >= 0 {
            parts.append(days == 0 ? "Exam today" : "Exam in \(days) day\(days == 1 ? "" : "s")")
        }
        return parts.joined(separator: " · ")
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
                            if card.topicCount > 0 && card.fraction > 0 {
                                ProgressRing(fraction: card.fraction, tint: .course(card.course.color), size: 20)
                                Text("\(Int((card.fraction * 100).rounded()))%")
                                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            } else {
                                Text("new").font(.caption).foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu { CourseMenuItems(course: card.course, includeOpen: true) }
                    if card.id != model.courses.last?.id { Divider().padding(.leading, 40) }
                }
                Divider().padding(.leading, 40)
                Button { model.push(.newCourse) } label: {
                    Label("New Course", systemImage: "plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            .card(padding: 2)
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

    var body: some View {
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
            } else {
                ConnectionSummary()
            }
        }
        .font(.callout)
        .padding(.horizontal, 14)
        .frame(height: 40)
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

/// The Study menu: copies a prompt and brings the AI app forward.
struct StudyMenu: View {
    @EnvironmentObject var model: AppModel
    var course: Course
    var section: CourseSection?
    var prominent = false

    var body: some View {
        let title = model.studyApp.map { "Study with \($0.title)" } ?? "Study"
        Menu {
            ForEach(StudyAction.allCases) { action in
                Button { model.study(action, course: course, section: section) } label: {
                    Label(action.title, systemImage: action.symbol)
                }
            }
        } label: {
            Label(title, systemImage: "graduationcap")
        } primaryAction: {
            model.study(.quiz, course: course, section: section)
        }
        .menuStyle(.button)
        .modifier(StudyButtonStyle(prominent: prominent))
        .fixedSize()
        .help("Click to start a quiz, or choose another way to study")
    }
}

private struct StudyButtonStyle: ViewModifier {
    var prominent: Bool
    func body(content: Content) -> some View {
        if prominent {
            content.actionButtonStyle(prominent: true).controlSize(.large)
        } else {
            content.actionButtonStyle(prominent: false).controlSize(.small)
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
        Menu("Study") {
            ForEach(StudyAction.allCases) { action in
                Button(action.title) { model.study(action, course: course) }
            }
        }
        Button("Add Files…") { model.chooseFiles(course: course.slug) }
        Divider()
        Button("Edit Course…") { model.push(.editCourse(course.slug)) }
        Button("Show in Finder") { NSWorkspace.shared.open(model.library.courseDir(course.slug)) }
    }
}
