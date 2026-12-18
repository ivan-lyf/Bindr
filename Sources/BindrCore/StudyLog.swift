import Foundation

/// One line of `_study/log.jsonl`. The log is append-only and is the source of truth for progress.
public struct StudyEvent: Codable, Sendable, Equatable {
    public var t: String
    /// `session_start`, `answer`, `session_end`
    public var type: String
    public var course: String?
    public var topic: String?
    public var correct: Bool?
    public var q: String?
    /// What the student thought (for wrong answers).
    public var note: String?
    /// The correct idea, for the mistakes list.
    public var fix: String?
    public var ref: String?
    public var mode: String?
    public var agent: String?
    public var summary: String?

    public init(t: String = BindrDate.stamp(), type: String, course: String? = nil, topic: String? = nil,
                correct: Bool? = nil, q: String? = nil, note: String? = nil, fix: String? = nil,
                ref: String? = nil, mode: String? = nil, agent: String? = nil, summary: String? = nil) {
        self.t = t
        self.type = type
        self.course = course
        self.topic = topic
        self.correct = correct
        self.q = q
        self.note = note
        self.fix = fix
        self.ref = ref
        self.mode = mode
        self.agent = agent
        self.summary = summary
    }

    public var date: Date? { BindrDate.parse(t) }
}

public enum StudyLog {
    /// Appends one event with `O_APPEND`, so the app and several servers can write safely.
    public static func append(_ event: StudyEvent, to url: URL) throws {
        try FileManager.default.ensureDirectory(url.deletingLastPathComponent())
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try enc.encode(event)
        data.append(0x0A)
        let fd = open(url.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else { throw BindrError.invalid("Couldn't open the study log.") }
        defer { close(fd) }
        let written = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        guard written == data.count else { throw BindrError.invalid("Couldn't write to the study log.") }
    }

    /// Reads every valid event, skipping damaged lines (e.g. from a bad merge).
    public static func read(_ url: URL) -> [StudyEvent] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let dec = JSONDecoder()
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            try? dec.decode(StudyEvent.self, from: Data(line.utf8))
        }
    }
}

// MARK: - Progress, spaced repetition and mistakes

public enum TopicStatus: String, Codable, Sendable, CaseIterable {
    case new, learning, shaky, mastered

    public var weight: Double {
        switch self {
        case .new: 0
        case .shaky: 0.25
        case .learning: 0.5
        case .mastered: 1
        }
    }
}

public struct TopicProgress: Sendable, Equatable {
    public var id: String
    public var status: TopicStatus = .new
    /// Leitner box index (0…4), nil until answered.
    public var box: Int?
    public var due: Date?
    public var correct = 0
    public var wrong = 0
    public var lastSeen: Date?

    public init(id: String) { self.id = id }
}

public struct Mistake: Sendable, Equatable {
    public var t: String
    public var topic: String
    public var question: String?
    public var thought: String?
    public var fix: String?
    public var ref: String?
    public var correctSince = 0
    public var resolved: Bool { correctSince >= 2 }
}

public struct StudyProgress: Sendable {
    /// Leitner intervals in days for boxes 0…4.
    public static let intervals = [1, 3, 7, 14, 30]

    public var topics: [String: TopicProgress] = [:]
    public var mistakes: [Mistake] = []
    public var lastSummary: String?
    public var lastSessionDate: Date?
    public var sessions = 0

    public var openMistakes: [Mistake] { mistakes.filter { !$0.resolved } }

    public init() {}

    public static func compute(_ events: [StudyEvent]) -> StudyProgress {
        var p = StudyProgress()
        let sorted = events.enumerated().sorted { a, b in
            let da = a.element.date ?? .distantPast, db = b.element.date ?? .distantPast
            return da == db ? a.offset < b.offset : da < db
        }.map(\.element)

        for e in sorted {
            switch e.type {
            case "answer":
                guard let topic = e.topic, !topic.isEmpty, let correct = e.correct else { continue }
                let when = e.date ?? Date()
                var tp = p.topics[topic] ?? TopicProgress(id: topic)
                if correct {
                    tp.correct += 1
                    tp.box = tp.box.map { min($0 + 1, intervals.count - 1) } ?? 0
                    for i in p.mistakes.indices where p.mistakes[i].topic == topic && !p.mistakes[i].resolved {
                        p.mistakes[i].correctSince += 1
                    }
                } else {
                    tp.wrong += 1
                    tp.box = 0
                    p.mistakes.append(Mistake(t: e.t, topic: topic, question: e.q, thought: e.note, fix: e.fix, ref: e.ref))
                }
                tp.due = Calendar.current.date(byAdding: .day, value: intervals[tp.box ?? 0], to: when)
                tp.lastSeen = when
                p.topics[topic] = tp
            case "session_start":
                p.sessions += 1
            case "session_end":
                if let s = e.summary, !s.isEmpty {
                    p.lastSummary = s
                    p.lastSessionDate = e.date
                }
            default:
                break
            }
        }

        // Status from the box and any open mistakes.
        let open = Set(p.openMistakes.map(\.topic))
        for (id, var tp) in p.topics {
            if open.contains(id) {
                tp.status = .shaky
            } else if (tp.box ?? 0) >= 3 {
                tp.status = .mastered
            } else {
                tp.status = .learning
            }
            p.topics[id] = tp
        }
        return p
    }

    /// Topics due for review by the end of today, most overdue first.
    public func due(asOf now: Date = Date()) -> [TopicProgress] {
        let endOfToday = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now
        return topics.values
            .filter { ($0.due ?? .distantFuture) < endOfToday }
            .sorted { ($0.due ?? .distantPast) < ($1.due ?? .distantPast) }
    }

    public func status(of topic: String) -> TopicStatus {
        topics[topic]?.status ?? .new
    }

    /// 0…1, counting every known topic (new topics count as 0).
    public func fraction(knownTopics: [String]) -> Double {
        let all = Set(knownTopics).union(topics.keys)
        guard !all.isEmpty else { return 0 }
        let sum = all.reduce(0.0) { $0 + status(of: $1).weight }
        return sum / Double(all.count)
    }
}
