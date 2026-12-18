import Foundation

/// The study actions shared by the popover's Study buttons and the MCP server's prompts.
public enum StudyAction: String, Sendable, CaseIterable, Identifiable {
    case study, quiz, flashcards, weakSpots = "review-weak-spots", examPlan = "exam-plan", explain
    public var id: String { rawValue }

    /// The specific ways to study, offered on right-click. `.study` picks among them by itself.
    public static var modes: [StudyAction] { allCases.filter { $0 != .study } }

    public var title: String {
        switch self {
        case .study: "Study"
        case .quiz: "Quiz me"
        case .flashcards: "Flashcards"
        case .weakSpots: "Review my weak spots"
        case .examPlan: "Exam plan"
        case .explain: "Explain a topic"
        }
    }

    public var symbol: String {
        switch self {
        case .study: "graduationcap"
        case .quiz: "checklist"
        case .flashcards: "rectangle.on.rectangle"
        case .weakSpots: "bandage"
        case .examPlan: "calendar"
        case .explain: "lightbulb"
        }
    }

    public var summary: String {
        switch self {
        case .study: "Picks what to do: mistakes first, then what's due, then new material"
        case .quiz: "Questions on a course or section, one at a time"
        case .flashcards: "Make flashcards from the material"
        case .weakSpots: "Go over open mistakes and due topics"
        case .examPlan: "A day-by-day plan until the exam"
        case .explain: "Have a topic explained from your notes"
        }
    }

    /// The prompt the student pastes (or picks from the AI app's prompt menu).
    public func prompt(courseName: String, course: String, section: String? = nil, topic: String? = nil) -> String {
        let scope = section.map { "\(courseName), \($0)" } ?? courseName
        let intro = "We're studying \(scope) in Bindr (course id `\(course)`)."
        switch self {
        case .study:
            // Short on purpose: students can type it themselves. The server's instructions say what a session is.
            return "Let's study \(scope) with Bindr."
        case .quiz:
            return "\(intro) Quiz me on it. Start a session, check what's due, then ask me one question at a time and record each answer."
        case .flashcards:
            return "\(intro) Make flashcards for the key ideas, show them to me, then save them with save_flashcards."
        case .weakSpots:
            return "\(intro) Review my weak spots: go through my open mistakes and due topics, re-teach what I got wrong, and test me again."
        case .examPlan:
            return "\(intro) Make me an exam plan: use my progress, due topics and mistakes to plan each day until the exam, and save it with save_note."
        case .explain:
            let what = topic.map { "“\($0)”" } ?? "a topic I'll name"
            return "\(intro) Explain \(what) using my notes, with citations, then check my understanding with a quick question."
        }
    }
}
