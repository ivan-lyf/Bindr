import SwiftUI
import BindrCore

/// Two cards inside the popover: name your first course, connect your AI. Adding files and
/// teaching style come later (the course screen and Settings ask for them).
struct OnboardingView: View {
    @EnvironmentObject var model: AppModel
    @State private var step = 0
    @State private var course: Course?

    @State private var name = ""
    @State private var icon = "book.closed"
    @State private var color = "blue"
    @State private var hasExam = false
    @State private var examDate = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @State private var justConnected: AIApp?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<2) { i in
                    Capsule().fill(i <= step ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(width: i == step ? 18 : 6, height: 6)
                }
            }
            .padding(.top, 14)
            .accessibilityLabel("Step \(step + 1) of 2")

            ScrollView {
                Group {
                    if step == 0 { nameStep } else { connectStep }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                if step == 1 {
                    Button("Back") { step = 0 }
                }
                Spacer()
                if step == 1 && justConnected == nil {
                    Button("Later") { next() }
                }
                Button(primaryTitle) { next() }
                    .actionButtonStyle(prominent: true)
                    .keyboardShortcut(.defaultAction)
                    .disabled(step == 0 && name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
        }
        .animation(.snappy, value: step)
    }

    private var primaryTitle: String {
        step == 0 ? "Create Course" : "Done"
    }

    private func next() {
        switch step {
        case 0:
            if course == nil {
                course = model.createCourse(name: name, icon: icon, color: color, examDate: hasExam ? examDate : nil)
            } else if var c = course {
                c.name = name; c.icon = icon; c.emoji = Course.emoji(for: icon); c.color = color; c.examDate = hasExam ? examDate : nil
                model.updateCourse(c)
                course = c
            }
            if course != nil { step = 1 }
        default:
            model.onboarded = true
            model.route = course.map { [.course($0.slug)] } ?? []
        }
    }

    // MARK: Steps

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Welcome to Bindr").font(.title2.weight(.bold))
                Text("Turn your slides, PDFs and notes into a library your AI can tutor you from. Start with one course.")
                    .foregroundStyle(.secondary)
            }
            CourseFields(name: $name, icon: $icon, color: $color, hasExam: $hasExam, examDate: $examDate)
        }
    }

    private var connectStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            ConnectPanel(justConnected: $justConnected)
            if let c = course {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Next, drop your slides and PDFs on the Bindr icon in the menu bar. Then ask your AI:")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    let prompt = "Let's study \(c.name)."
                    HStack {
                        Text("“\(prompt)”").font(.callout).textSelection(.enabled)
                        Spacer()
                        Button("Copy") { model.copy(prompt); model.show("Copied.") }
                    }
                    .card(padding: 10)
                }
            }
        }
    }
}
