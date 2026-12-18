import SwiftUI
import BindrCore

/// New Course and Edit Course.
struct CourseEditor: View {
    @EnvironmentObject var model: AppModel
    let existing: Course?

    @State private var name = ""
    @State private var emoji = "📘"
    @State private var color = "blue"
    @State private var hasExam = false
    @State private var examDate = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: existing == nil ? "New Course" : "Edit Course", back: model.pop)
            Divider()
            ScrollView {
                CourseFields(name: $name, emoji: $emoji, color: $color, hasExam: $hasExam, examDate: $examDate)
                    .padding(14)
                if existing != nil {
                    Button("Delete Course…", role: .destructive) { confirmDelete = true }
                        .buttonStyle(.borderless)
                        .padding(.top, 8)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel", action: model.pop).keyboardShortcut(.cancelAction)
                Button(existing == nil ? "Create" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
        }
        .onAppear(perform: load)
        .alert("Delete “\(existing?.name ?? "")”?", isPresented: $confirmDelete) {
            Button("Move to Trash", role: .destructive) { if let c = existing { model.deleteCourse(c.slug) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The course folder, its notes and its study progress move to the Trash. You can restore them from there.")
        }
    }

    private func load() {
        guard let c = existing else { return }
        name = c.name
        emoji = c.emoji
        color = c.color
        hasExam = c.examDate != nil
        if let d = c.examDate { examDate = d }
    }

    private func save() {
        if var c = existing {
            c.name = name.trimmingCharacters(in: .whitespaces)
            c.emoji = emoji
            c.color = color
            c.examDate = hasExam ? examDate : nil
            model.updateCourse(c)
            model.pop()
        } else if let c = model.createCourse(name: name, emoji: emoji, color: color, examDate: hasExam ? examDate : nil) {
            model.route = [.course(c.slug)]
        }
    }
}

/// The fields shared by the editor and onboarding.
struct CourseFields: View {
    @Binding var name: String
    @Binding var emoji: String
    @Binding var color: String
    @Binding var hasExam: Bool
    @Binding var examDate: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Name").font(.subheadline.weight(.semibold))
                TextField("e.g. BIO 110 – Cell Biology", text: $name)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Icon").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 4), count: 8), spacing: 4) {
                    ForEach(Emoji.suggestions, id: \.self) { e in
                        Button { emoji = e } label: {
                            Text(e).font(.title3)
                                .frame(width: 34, height: 34)
                                .background(emoji == e ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Icon \(e)")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Color").font(.subheadline.weight(.semibold))
                HStack(spacing: 8) {
                    ForEach(Course.colors, id: \.self) { c in
                        Button { color = c } label: {
                            Circle().fill(Color.course(c))
                                .frame(width: 20, height: 20)
                                .overlay(Circle().strokeBorder(.white, lineWidth: color == c ? 2 : 0))
                                .overlay(Circle().strokeBorder(Color.primary.opacity(color == c ? 0.5 : 0), lineWidth: 1).padding(-2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(c)
                        .accessibilityAddTraits(color == c ? .isSelected : [])
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Exam date", isOn: $hasExam.animation())
                    .font(.subheadline.weight(.semibold))
                if hasExam {
                    DatePicker("Exam", selection: $examDate, in: Date()..., displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.field)
                    Text("Bindr counts down to the exam and focuses your last week on review.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
