import Foundation

/// `.bindr/preferences.json`, edited from the "How I learn" screen.
public struct Preferences: Codable, Sendable, Equatable {
    public enum Style: String, Codable, Sendable, CaseIterable, Identifiable {
        case socratic, clear, brief, beginner
        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .socratic: "Ask me questions"
            case .clear: "Explain clearly"
            case .brief: "Keep it short"
            case .beginner: "Start from the basics"
            }
        }

        public var summary: String {
            switch self {
            case .socratic: "Guides you with questions so you work it out yourself."
            case .clear: "Step-by-step explanations with examples."
            case .brief: "Short answers and quick checks."
            case .beginner: "No jargon. Builds up from the very beginning."
            }
        }

        public var symbol: String {
            switch self {
            case .socratic: "questionmark.bubble"
            case .clear: "list.number"
            case .brief: "bolt"
            case .beginner: "leaf"
            }
        }

        var instruction: String {
            switch self {
            case .socratic: "Teach Socratically: ask guiding questions and let the student reason before you explain."
            case .clear: "Explain clearly and step by step, with a concrete example for each idea."
            case .brief: "Be brief: short explanations, then check understanding with a quick question."
            case .beginner: "Assume no background: avoid jargon, define every term, build up from basics."
            }
        }
    }

    public struct Quiz: Codable, Sendable, Equatable {
        public var length: Int = 5
        /// `mixed`, `multiple_choice` or `open`.
        public var format: String = "mixed"
        public init() {}
    }

    public var style: Style = .socratic
    public var honestyGuard: Bool = true
    public var onlyMyMaterial: Bool = true
    public var citeSources: Bool = true
    public var language: String = "en"
    public var quiz: Quiz = Quiz()
    public var sessionWrapup: Bool = true

    public init() {}

    enum CodingKeys: String, CodingKey {
        case style, honestyGuard = "honesty_guard", onlyMyMaterial = "only_my_material"
        case citeSources = "cite_sources", language, quiz, sessionWrapup = "session_wrapup"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Preferences()
        style = (try? c.decodeIfPresent(Style.self, forKey: .style)) ?? d.style
        honestyGuard = try c.decodeIfPresent(Bool.self, forKey: .honestyGuard) ?? d.honestyGuard
        onlyMyMaterial = try c.decodeIfPresent(Bool.self, forKey: .onlyMyMaterial) ?? d.onlyMyMaterial
        citeSources = try c.decodeIfPresent(Bool.self, forKey: .citeSources) ?? d.citeSources
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? d.language
        quiz = try c.decodeIfPresent(Quiz.self, forKey: .quiz) ?? d.quiz
        sessionWrapup = try c.decodeIfPresent(Bool.self, forKey: .sessionWrapup) ?? d.sessionWrapup
    }

    // MARK: Load / save

    public static func load(_ library: Library) -> Preferences {
        guard let data = try? Data(contentsOf: library.preferencesFile),
              let prefs = try? JSONDecoder().decode(Preferences.self, from: data) else { return Preferences() }
        return prefs
    }

    public func save(_ library: Library) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.ensureDirectory(library.metaDir)
        try enc.encode(self).write(to: library.preferencesFile, options: .atomic)
    }

    /// Applies overrides from a course's front matter (same keys as preferences.json).
    public func applying(_ overrides: [String: String]) -> Preferences {
        var p = self
        func bool(_ k: String) -> Bool? {
            overrides[k].map { ["true", "yes", "on", "1"].contains($0.lowercased()) }
        }
        if let s = overrides["style"].flatMap(Style.init(rawValue:)) { p.style = s }
        if let b = bool("honesty_guard") { p.honestyGuard = b }
        if let b = bool("only_my_material") { p.onlyMyMaterial = b }
        if let b = bool("cite_sources") { p.citeSources = b }
        if let b = bool("session_wrapup") { p.sessionWrapup = b }
        if let l = overrides["language"], !l.isEmpty { p.language = l }
        if let n = overrides["quiz_length"].flatMap(Int.init) { p.quiz.length = n }
        return p
    }

    // MARK: Instructions for the AI

    /// The tutoring rules shared by the MCP server instructions and the AGENTS.md managed block.
    public func tutorRules(examSoon: Bool = false) -> [String] {
        var rules = [style.instruction]
        if honestyGuard {
            rules.append("Honesty guard: on homework or graded work, give hints and guiding questions, never the final answer.")
        }
        if onlyMyMaterial {
            rules.append("Use only the student's course material. If it doesn't cover something, say so before using outside knowledge.")
        }
        if citeSources {
            rules.append("Cite the material you use as `file.md#p12` (course-relative path and page).")
        }
        if language != "en" {
            let name = Locale.current.localizedString(forLanguageCode: language) ?? language
            rules.append("Reply in \(name) (language code `\(language)`).")
        }
        let format = quiz.format == "mixed" ? "a mix of multiple-choice and open questions" : quiz.format.replacingOccurrences(of: "_", with: " ") + " questions"
        rules.append("Quizzes: \(quiz.length) questions, \(format), one at a time. Wait for each answer.")
        rules.append("After every quiz answer, call `record_answer` with a short topic id from `list_topics`.")
        if sessionWrapup {
            rules.append("Start with `start_session`. When the student is done, summarize what went well and what to review, then call `end_session`.")
        }
        if examSoon {
            rules.append("The exam is within 7 days: focus on due topics, open mistakes and exam-style practice.")
        }
        return rules
    }
}
