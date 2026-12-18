import SwiftUI
import BindrCore

/// "Add “Lecture 7.pdf” to…": pick a course and section for dropped files.
struct AddToView: View {
    @EnvironmentObject var model: AppModel
    let drop: PendingDrop

    @State private var course = ""
    @State private var section = ""
    @State private var newSectionName = ""
    @State private var newCourseName = ""

    private static let newSectionTag = "__new__"

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: title)
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                fileList
                if model.courses.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Course").font(.subheadline.weight(.semibold))
                        TextField("Name your first course, e.g. CS 101", text: $newCourseName)
                            .textFieldStyle(.roundedBorder)
                    }
                } else {
                    Picker("Course", selection: $course) {
                        ForEach(model.courses) { card in
                            Label { Text(card.course.name) } icon: { Image(systemName: card.course.icon ?? "book.closed") }.tag(card.course.slug)
                        }
                    }
                    .onChange(of: course) { _, _ in pickSection() }
                }
                Picker("Section", selection: $section) {
                    ForEach(sections) { s in Text(s.name).tag(s.slug) }
                    if !sections.isEmpty { Divider() }
                    Text("New section…").tag(Self.newSectionTag)
                }
                if section == Self.newSectionTag {
                    TextField("Section name", text: $newSectionName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(add)
                }
                Text("Bindr keeps the originals and turns them into notes your AI can read. This takes a moment per file.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
            Spacer()
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { model.pendingDrop = nil }.keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canAdd)
            }
            .padding(12)
        }
        .onAppear {
            course = drop.course ?? model.continueCard?.course.slug ?? model.courses.first?.course.slug ?? ""
            pickSection()
            if let s = drop.section { section = s }
        }
    }

    private var title: String {
        drop.urls.count == 1 ? "Add “\(drop.urls[0].lastPathComponent)” to…" : "Add \(drop.urls.count) files to…"
    }

    private var sections: [CourseSection] {
        model.card(course)?.sections.map(\.section) ?? []
    }

    private var fileList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(drop.urls.prefix(4), id: \.self) { url in
                Label(url.lastPathComponent, systemImage: "doc")
                    .lineLimit(1).truncationMode(.middle)
                    .font(.callout)
            }
            if drop.urls.count > 4 {
                Text("and \(drop.urls.count - 4) more").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Suggests the section used last for this course, else a new "Week N".
    private func pickSection() {
        let secs = sections
        if let last = model.lastSection(for: course), secs.contains(where: { $0.slug == last }) {
            section = last
        } else if let first = secs.last {
            section = first.slug
        } else {
            section = Self.newSectionTag
        }
        newSectionName = "Week \(secs.count + 1)"
    }

    private var canAdd: Bool {
        if model.courses.isEmpty && newCourseName.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        if section == Self.newSectionTag && newSectionName.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        return model.courses.isEmpty || !course.isEmpty
    }

    private func add() {
        guard canAdd else { return }
        var courseSlug = course
        if model.courses.isEmpty {
            guard let c = model.createCourse(name: newCourseName, icon: "book.closed", color: "blue", examDate: nil) else { return }
            courseSlug = c.slug
            model.onboarded = true
        }
        var sectionSlug = section
        if section == Self.newSectionTag {
            guard let s = model.createSection(courseSlug, name: newSectionName) else { return }
            sectionSlug = s.slug
        }
        model.enqueue(drop.urls, course: courseSlug, section: sectionSlug)
        if model.onboarded { model.route = [.course(courseSlug)] }
    }
}
