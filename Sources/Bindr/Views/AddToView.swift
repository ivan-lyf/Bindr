import SwiftUI
import BindrCore

/// "Add “Lecture 7.pdf” to…": the only question is which course. Bindr picks the section
/// (this week's, or a new "Week N"); "Change" lets the student pick another.
struct AddToView: View {
    @EnvironmentObject var model: AppModel
    let drop: PendingDrop

    @State private var course = ""
    @State private var choice: SectionChoice = .new("Week 1")
    @State private var newCourseName = ""
    @State private var namingSection = false
    @State private var sectionName = ""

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
                            .onSubmit(add)
                    }
                } else {
                    Picker("Course", selection: $course) {
                        ForEach(model.courses) { card in
                            Label { Text(card.course.name) } icon: { Image(systemName: card.course.icon ?? "book.closed") }.tag(card.course.slug)
                        }
                    }
                    .onChange(of: course) { _, _ in choice = model.autoSection(for: course) }
                    sectionLine
                }
            }
            .padding(16)
            Spacer()
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { model.pendingDrop = nil }.keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .actionButtonStyle(prominent: true)
                    .disabled(!canAdd)
            }
            .padding(12)
        }
        .onAppear {
            course = drop.course ?? model.continueCard?.course.slug ?? model.courses.first?.course.slug ?? ""
            if let slug = drop.section, let s = sections.first(where: { $0.slug == slug }) {
                choice = .existing(s)
            } else {
                choice = model.autoSection(for: course)
            }
        }
        .alert("New section", isPresented: $namingSection) {
            TextField("e.g. Week 3: Sorting", text: $sectionName)
            Button("OK") {
                let name = sectionName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { choice = .new(name) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// "Goes in Week 3 · Change"
    private var sectionLine: some View {
        HStack(spacing: 4) {
            Text("Goes in").foregroundStyle(.secondary)
            Text(choice.name).fontWeight(.medium)
            if case .new = choice { Text("(new)").foregroundStyle(.secondary) }
            Spacer()
            Menu("Change") {
                ForEach(sections) { s in
                    Button(s.name) { choice = .existing(s) }
                }
                if !sections.isEmpty { Divider() }
                Button("New Section…") { sectionName = ""; namingSection = true }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .font(.callout)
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

    private var canAdd: Bool {
        model.courses.isEmpty ? !newCourseName.trimmingCharacters(in: .whitespaces).isEmpty : !course.isEmpty
    }

    private func add() {
        guard canAdd else { return }
        var courseSlug = course
        var section = choice
        if model.courses.isEmpty {
            guard let c = model.createCourse(name: newCourseName, icon: "book.closed", color: "blue", examDate: nil) else { return }
            courseSlug = c.slug
            section = model.autoSection(for: courseSlug)
            model.onboarded = true
        }
        guard let sectionSlug = model.resolve(section, course: courseSlug) else { return }
        model.enqueue(drop.urls, course: courseSlug, section: sectionSlug)
        if model.onboarded { model.route = [.course(courseSlug)] }
    }
}
