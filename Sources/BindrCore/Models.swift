import Foundation

/// `.bindr/library.json`: course order and display names that don't fit elsewhere.
public struct Manifest: Codable, Sendable, Equatable {
    public var schema: Int = 1
    public var id: String = UUID().uuidString
    public var appVersion: String = BindrInfo.version
    public var courses: [String] = []
    /// `"cs101/week-03-sorting": "Week 3: Sorting"`
    public var sections: [String: String] = [:]

    public init() {}

    enum CodingKeys: String, CodingKey {
        case schema, id, appVersion = "app_version", courses, sections
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decodeIfPresent(Int.self, forKey: .schema) ?? 1
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        appVersion = try c.decodeIfPresent(String.self, forKey: .appVersion) ?? BindrInfo.version
        courses = try c.decodeIfPresent([String].self, forKey: .courses) ?? []
        sections = try c.decodeIfPresent([String: String].self, forKey: .sections) ?? [:]
    }
}

public enum BindrInfo {
    public static let version = "0.1.0"
    public static let converterName = "bindr \(version) (pdfkit + vision)"
}

/// A course folder with its `course.md`.
public struct Course: Sendable, Identifiable, Hashable {
    public var slug: String
    public var name: String
    public var emoji: String
    /// An SF Symbol name shown on a tile in the course color. Courses made before icons had
    /// only an emoji; the emoji is still written so Markdown and the AI see a picture too.
    public var icon: String?
    public var color: String
    public var examDate: Date?
    /// Per-course preference overrides read from `course.md` (e.g. `style: brief`).
    public var overrides: [String: String]

    public var id: String { slug }

    public init(slug: String, name: String, emoji: String = "📘", icon: String? = nil, color: String = "blue",
                examDate: Date? = nil, overrides: [String: String] = [:]) {
        self.slug = slug
        self.name = name
        self.emoji = emoji
        self.icon = icon
        self.color = color
        self.examDate = examDate
        self.overrides = overrides
    }

    static let knownKeys: Set<String> = ["name", "emoji", "icon", "color", "exam_date"]

    /// Course icons: an SF Symbol and the emoji that stands for it in Markdown.
    public static let icons: [(symbol: String, emoji: String)] = [
        ("book.closed", "📘"), ("laptopcomputer", "💻"), ("function", "➗"), ("atom", "⚛️"),
        ("flask", "🧪"), ("leaf", "🌿"), ("brain.head.profile", "🧠"), ("stethoscope", "🩺"),
        ("globe.americas", "🌍"), ("building.columns", "🏛️"), ("chart.bar.xaxis", "📊"), ("dollarsign.circle", "💰"),
        ("scalemass", "⚖️"), ("paintpalette", "🎨"), ("music.note", "🎵"), ("character.book.closed", "🔤"),
    ]

    public static func emoji(for symbol: String) -> String {
        icons.first { $0.symbol == symbol }?.emoji ?? "📘"
    }
    public static let colors = ["blue", "purple", "pink", "red", "orange", "yellow", "green", "teal", "gray"]

    public func daysToExam(from now: Date = Date()) -> Int? {
        examDate.map { BindrDate.daysUntil($0, from: now) }
    }
}

public struct CourseSection: Sendable, Identifiable, Hashable {
    public var course: String
    public var slug: String
    public var name: String
    public var id: String { "\(course)/\(slug)" }

    public init(course: String, slug: String, name: String) {
        self.course = course
        self.slug = slug
        self.name = name
    }
}

/// A converted note inside a section.
public struct StudyMaterial: Sendable, Identifiable, Hashable {
    /// Library-relative path of the `.md` file.
    public var path: String
    public var title: String
    public var type: String
    public var pages: Int?
    /// Course-relative path of the original file, if kept.
    public var source: String?
    public var id: String { path }

    public init(path: String, title: String, type: String, pages: Int? = nil, source: String? = nil) {
        self.path = path
        self.title = title
        self.type = type
        self.pages = pages
        self.source = source
    }
}

/// A topic extracted from headings, or introduced by the AI through `record_answer`.
public struct Topic: Sendable, Codable, Hashable, Identifiable {
    public var id: String
    public var title: String
    /// Library-relative file the topic came from (nil when it only exists in the log).
    public var file: String?

    public init(id: String, title: String, file: String? = nil) {
        self.id = id
        self.title = title
        self.file = file
    }
}
