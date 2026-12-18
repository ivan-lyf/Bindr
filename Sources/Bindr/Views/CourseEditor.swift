import SwiftUI
import BindrCore

/// New Course and Edit Course.
struct CourseEditor: View {
    @EnvironmentObject var model: AppModel
    let existing: Course?

    @State private var name = ""
    @State private var icon = "book.closed"
    @State private var color = "blue"
    @State private var hasExam = false
    @State private var examDate = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: existing == nil ? "New Course" : "Edit Course", back: model.pop)
            Divider()
            ScrollView {
                CourseFields(name: $name, icon: $icon, color: $color, hasExam: $hasExam, examDate: $examDate)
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
                    .actionButtonStyle(prominent: true)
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
        icon = c.icon ?? Course.icons.first { $0.emoji == c.emoji }?.symbol ?? "book.closed"
        color = c.color
        hasExam = c.examDate != nil
        if let d = c.examDate { examDate = d }
    }

    private func save() {
        if var c = existing {
            c.name = name.trimmingCharacters(in: .whitespaces)
            c.icon = icon
            c.emoji = Course.emoji(for: icon)
            c.color = color
            c.examDate = hasExam ? examDate : nil
            model.updateCourse(c)
            model.pop()
        } else if let c = model.createCourse(name: name, icon: icon, color: color, examDate: hasExam ? examDate : nil) {
            model.route = [.course(c.slug)]
        }
    }
}

/// The fields shared by the editor and onboarding.
struct CourseFields: View {
    @Binding var name: String
    @Binding var icon: String
    @Binding var color: String
    @Binding var hasExam: Bool
    @Binding var examDate: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                CourseIcon(symbol: icon, color: color, size: 48)
                    .animation(.snappy(duration: 0.15), value: icon)
                    .animation(.snappy(duration: 0.15), value: color)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Name").font(.caption).foregroundStyle(.secondary)
                    TextField("e.g. BIO 110 – Cell Biology", text: $name)
                        .textFieldStyle(.roundedBorder)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 0) {
                    ForEach(Course.colors, id: \.self) { c in
                        Button { color = c } label: {
                            Circle().fill(Color.course(c))
                                .frame(width: 20, height: 20)
                                .padding(3)
                                .overlay(Circle().strokeBorder(Color.course(c), lineWidth: color == c ? 2 : 0))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .help(c.capitalized)
                        .accessibilityLabel(c.capitalized)
                        .accessibilityAddTraits(color == c ? .isSelected : [])
                    }
                }
                Divider()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                    ForEach(Course.icons, id: \.symbol) { item in
                        Button { icon = item.symbol } label: {
                            Image(systemName: item.symbol)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(icon == item.symbol ? .white : .primary)
                                .frame(width: 32, height: 32)
                                .background(icon == item.symbol ? Color.course(color) : Color.primary.opacity(0.06),
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.symbol.replacingOccurrences(of: ".", with: " "))
                        .accessibilityAddTraits(icon == item.symbol ? .isSelected : [])
                    }
                }
            }
            .card()
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Exam date", isOn: $hasExam.animation())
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
