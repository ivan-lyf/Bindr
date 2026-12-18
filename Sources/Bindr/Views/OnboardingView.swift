import SwiftUI
import BindrCore

/// Four cards inside the popover: name a course, drop a file, how you learn, connect your AI.
struct OnboardingView: View {
    @EnvironmentObject var model: AppModel
    @State private var step = 0
    @State private var course: Course?

    @State private var name = ""
    @State private var icon = "book.closed"
    @State private var color = "blue"
    @State private var hasExam = false
    @State private var examDate = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
    @State private var dropTargeted = false
    @State private var justConnected: AIApp?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<4) { i in
                    Capsule().fill(i <= step ? Color.accentColor : Color.secondary.opacity(0.25))
                        .frame(width: i == step ? 18 : 6, height: 6)
                }
            }
            .padding(.top, 14)
            .accessibilityLabel("Step \(step + 1) of 4")

            ScrollView {
                Group {
                    switch step {
                    case 0: nameStep
                    case 1: dropStep
                    case 2: learnStep
                    default: connectStep
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                if step > 0 && step < 3 {
                    Button("Back") { step -= 1 }
                }
                Spacer()
                if step == 1 || step == 3 {
                    Button(step == 3 ? "Later" : "Skip") { next() }
                }
                Button(primaryTitle) { next() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(step == 0 && name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
        }
        .animation(.snappy, value: step)
    }

    private var primaryTitle: String {
        switch step {
        case 0: "Create Course"
        case 3: "Done"
        default: "Continue"
        }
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
        case 2:
            model.savePreferences()
            step = 3
        case 3:
            model.onboarded = true
            model.route = course.map { [.course($0.slug)] } ?? []
        default:
            step += 1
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

    private var dropStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add your first file").font(.title2.weight(.bold))
            Text("Drop lecture slides, a PDF, a Word document or a photo of your notes. Later you can drop files straight onto the menu bar icon.")
                .foregroundStyle(.secondary)

            VStack(spacing: 10) {
                Image(systemName: "arrow.down.doc").font(.system(size: 34)).foregroundStyle(.secondary)
                Text("Drop a file here").font(.headline)
                Button("Choose File…") { if let c = course { model.chooseFiles(course: c.slug) } }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .background(RoundedRectangle(cornerRadius: 14).strokeBorder(dropTargeted ? Color.accentColor : .secondary.opacity(0.4),
                                                                         style: StrokeStyle(lineWidth: 2, dash: [7])))
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                loadURLs(providers) { urls in
                    guard let c = course else { return }
                    let files = model.supportedFiles(in: urls).files
                    guard !files.isEmpty else { model.show("Bindr can't read that file yet."); return }
                    let section = model.card(c.slug)?.sections.first?.section ?? model.createSection(c.slug, name: "Week 1")
                    if let section { model.enqueue(files, course: c.slug, section: section.slug) }
                }
                return true
            }

            ForEach(model.jobs) { job in
                HStack {
                    switch job.state {
                    case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    default: ProgressView().controlSize(.small)
                    }
                    Text(job.fileName).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if job.state == .converting { Text("\(Int(job.progress * 100))%").monospacedDigit().foregroundStyle(.secondary) }
                    if job.state == .done { Text("Ready").foregroundStyle(.secondary) }
                }
                .font(.callout)
            }

            Label("macOS may ask whether Bindr can use your Documents folder. Click Allow: that's where your library lives.",
                  systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var learnStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("How do you like to learn?").font(.title2.weight(.bold))
            Text("Your AI follows these whenever you study with Bindr. You can change them anytime in Settings.")
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(Preferences.Style.allCases) { s in
                    Button { model.prefs.style = s } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: s.symbol).font(.title3)
                                .foregroundStyle(model.prefs.style == s ? Color.accentColor : .secondary)
                            Text(s.title).font(.subheadline.weight(.semibold))
                            Text(s.summary).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                        .card(tint: model.prefs.style == s ? .accentColor : nil, padding: 10)
                        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(model.prefs.style == s ? Color.accentColor : .clear, lineWidth: 2))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.prefs.style == s ? .isSelected : [])
                }
            }
            Toggle(isOn: $model.prefs.honestyGuard) {
                Text("Hints, not answers")
                Text("On homework, the AI helps you get there yourself.")
            }
        }
    }

    private var connectStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            ConnectPanel(justConnected: $justConnected)
            if let c = course {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Then try this in your AI chat:").font(.subheadline.weight(.semibold))
                    let prompt = "Quiz me on what I just added to \(c.name)."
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
