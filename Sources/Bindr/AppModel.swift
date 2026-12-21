import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
import BindrCore
import BindrConvert

enum Route: Hashable {
    case course(String)
    case newCourse
    case editCourse(String)
    case connect
    case history(StudyMaterial)
}

struct CourseCard: Identifiable {
    var course: Course
    var sections: [SectionCard]
    var fraction: Double
    var dueToday: Int
    var openMistakes: Int
    var topicCount: Int
    var lastSummary: String?
    var lastActivity: Date?
    /// What to review now: topics with open mistakes first, then topics due today.
    var review: [ReviewItem] = []
    /// Topics found in each note, by library-relative path.
    var topicsPerFile: [String: Int] = [:]
    var id: String { course.slug }
    var fileCount: Int { sections.reduce(0) { $0 + $1.materials.count } }
}

enum SectionChoice: Hashable {
    case existing(CourseSection)
    case new(String)

    var name: String {
        switch self {
        case .existing(let s): s.name
        case .new(let name): name
        }
    }
}

extension CourseCard {
    /// "22% mastered · 2 to review · exam in 12 days"
    var summaryLine: String {
        var parts: [String] = []
        if fileCount == 0 { parts.append("No files yet") }
        else if topicCount > 0 { parts.append("\(Int((fraction * 100).rounded()))% mastered") }
        else { parts.append("\(fileCount) file\(fileCount == 1 ? "" : "s")") }
        if !review.isEmpty { parts.append("\(review.count) to review") }
        if let days = course.daysToExam(), days >= 0 {
            parts.append(days == 0 ? "exam today" : "exam in \(days) day\(days == 1 ? "" : "s")")
        }
        return parts.joined(separator: " · ")
    }
}

struct LineChange: Hashable {
    var added: Int
    var removed: Int
}

struct ReviewItem: Identifiable, Hashable {
    var id: String
    var title: String
    var isMistake: Bool

    init(id: String, title: String, isMistake: Bool) {
        self.id = id
        // Slide titles are often all lowercase ("temporal reuse"); show them like titles.
        self.title = title.prefix(1).uppercased() + title.dropFirst()
        self.isMistake = isMistake
    }
}

struct SectionCard: Identifiable {
    var section: CourseSection
    var materials: [StudyMaterial]
    var id: String { section.id }
}

struct ImportJob: Identifiable, Codable, Equatable {
    enum State: String, Codable { case waiting, converting, done, failed }
    var id = UUID()
    var source: URL
    var course: String
    var section: String
    var state: State = .waiting
    var progress: Double = 0
    var error: String?
    var fileName: String { source.lastPathComponent }
}

/// Files waiting for the "Add to…" step.
struct PendingDrop: Equatable {
    var urls: [URL]
    var course: String?
    var section: String?
}

@MainActor
final class AppModel: ObservableObject {
    enum IconState: Equatable { case idle, converting(Double), done, attention }

    static let popoverSize = CGSize(width: 380, height: 560)

    static var storedLibraryRoot: URL {
        if let path = UserDefaults.standard.string(forKey: "libraryPath"), !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return Library.defaultRoot
    }

    let library: Library
    var store: LibraryStore { LibraryStore(library) }

    @Published var courses: [CourseCard] = []
    @Published var prefs: Preferences
    @Published var jobs: [ImportJob] = []
    @Published var route: [Route] = []
    @Published var pendingDrop: PendingDrop?
    @Published var toast: String?
    @Published var mcpStatus = MCPStatus()
    @Published var iconState: IconState = .idle
    @Published var onboarded: Bool {
        didSet { UserDefaults.standard.set(onboarded, forKey: "onboarded") }
    }
    @Published var preferredAI: AIApp? {
        didSet { UserDefaults.standard.set(preferredAI?.rawValue, forKey: "preferredAI") }
    }
    @Published var setupError: String?

    var showPopover: () -> Void = {}
    /// Opens the settings window; the argument picks a tab (0 General, 1 Learning, 2 Connections).
    var openSettings: (Int?) -> Void = { _ in }
    var closePopover: () -> Void = {}
    var setPopoverPinned: (Bool) -> Void = { _ in }

    private(set) lazy var history = History(library: library)
    private var historyChain: Task<Void, Never>?
    private var autosave: Task<Void, Never>?
    private var watcher: LibraryWatcher?
    private var worker: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var doneFlash: Task<Void, Never>?

    init(library: Library) {
        self.library = library
        self.prefs = Preferences.load(library)
        self.onboarded = UserDefaults.standard.bool(forKey: "onboarded")
        self.preferredAI = UserDefaults.standard.string(forKey: "preferredAI").flatMap(AIApp.init(rawValue:))
        do {
            try store.ensureLibrary()
            try? Connections.writeProjectConfig(server: mcpServerURL, library: library)
        } catch {
            setupError = "Bindr couldn't create its library folder at \(library.root.path). \(error.localizedDescription)"
        }
        prefs = Preferences.load(library)
        reload()
        if !courses.isEmpty && !onboarded { onboarded = true }
        restoreJobs()
        if setupError == nil { startAutosave() }
        if UserDefaults.standard.bool(forKey: "notificationsAsked") { requestNotificationPermission() }
        if isBundledApp && !UserDefaults.standard.bool(forKey: "loginItemConfigured") {
            UserDefaults.standard.set(true, forKey: "loginItemConfigured")
            try? SMAppService.mainApp.register()   // on by default; can be turned off in Settings
        }
    }

    // MARK: - Environment

    var isBundledApp: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    /// `bindr-mcp` sits next to the app's executable (Contents/MacOS in the bundle, .build/… in development).
    var mcpServerURL: URL {
        (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0]))
            .resolvingSymlinksInPath()
            .deletingLastPathComponent()
            .appending(path: "bindr-mcp")
    }

    // MARK: - Loading

    func reload() {
        let store = self.store
        courses = store.courses().map { course in
            let events = StudyLog.read(library.logFile(course.slug))
            let progress = StudyProgress.compute(events)
            let topics = store.topics(course.slug, events: events)
            let sections = store.sections(course.slug).map { SectionCard(section: $0, materials: store.materials(course.slug, section: $0.slug)) }
            let titles = Dictionary(topics.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
            var review: [ReviewItem] = []
            for m in progress.openMistakes where !review.contains(where: { $0.id == m.topic }) {
                review.append(ReviewItem(id: m.topic, title: titles[m.topic] ?? Slug.humanize(m.topic), isMistake: true))
            }
            for t in progress.due() where !review.contains(where: { $0.id == t.id }) {
                review.append(ReviewItem(id: t.id, title: titles[t.id] ?? Slug.humanize(t.id), isMistake: false))
            }
            var perFile: [String: Int] = [:]
            for t in topics { if let f = t.file { perFile[f, default: 0] += 1 } }
            return CourseCard(
                course: course, sections: sections,
                fraction: progress.fraction(knownTopics: topics.map(\.id)),
                dueToday: progress.due().count,
                openMistakes: progress.openMistakes.count,
                topicCount: topics.count,
                lastSummary: progress.lastSummary,
                lastActivity: events.last?.date,
                review: review,
                topicsPerFile: perFile
            )
        }
        mcpStatus = MCPStatus.load(library)
    }

    func card(_ slug: String) -> CourseCard? {
        courses.first { $0.course.slug == slug }
    }

    /// The course to suggest on the home screen: most recent activity, else the nearest exam, else the first.
    var continueCard: CourseCard? {
        courses.max { a, b in
            (a.lastActivity ?? .distantPast, a.dueToday) < (b.lastActivity ?? .distantPast, b.dueToday)
        }.flatMap { $0.lastActivity == nil && $0.fileCount == 0 ? nil : $0 }
    }

    // MARK: - Navigation

    func push(_ r: Route) { route.append(r) }
    func pop() { if !route.isEmpty { route.removeLast() } }
    func goHome() { route = [] }

    func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    // MARK: - Courses and sections

    @discardableResult
    func createCourse(name: String, icon: String, color: String, examDate: Date?) -> Course? {
        do {
            let course = try store.createCourse(name: name, icon: icon, color: color, examDate: examDate)
            snapshot("Added the course “\(course.name)”")
            reload()
            return course
        } catch {
            show(error.localizedDescription)
            return nil
        }
    }

    func updateCourse(_ course: Course) {
        do {
            try store.updateCourse(course)
            snapshot("Edited “\(course.name)”")
        } catch { show(error.localizedDescription) }
        reload()
    }

    func deleteCourse(_ slug: String) {
        do {
            let name = store.course(slug)?.name ?? slug
            try store.deleteCourse(slug)
            snapshot("Removed the course “\(name)”")
            show("Moved the course to the Trash.")
        } catch { show(error.localizedDescription) }
        goHome()
        reload()
    }

    @discardableResult
    func createSection(_ course: String, name: String) -> CourseSection? {
        do {
            let s = try store.createSection(course, name: name)
            snapshot("Added the section “\(s.name)”")
            reload()
            return s
        } catch {
            show(error.localizedDescription)
            return nil
        }
    }

    func renameSection(_ section: CourseSection, to name: String) {
        try? store.renameSection(section, to: name)
        snapshot("Renamed “\(section.name)” to “\(name)”")
        reload()
    }

    func deleteMaterial(_ m: StudyMaterial) {
        do {
            let moved = try store.deleteMaterial(m)
            snapshot("Removed “\(m.title)”")
            setUndo("Remove “\(m.title)”") { [weak self] in
                guard let self else { return }
                try self.store.undoDelete(moved, material: m)
                self.snapshot("Put back “\(m.title)”")
            }
            show("Moved “\(m.title)” to the Trash. ⌘Z to undo.")
        } catch { show(error.localizedDescription) }
        reload()
    }

    /// A click on a "Ready to study" notification: "Study Now" starts a quiz on that section,
    /// a click on the notification itself opens the course.
    func handleNotification(action: String, course slug: String, section: String) {
        guard let course = store.course(slug) else { return }
        if action == "study" {
            let s = store.sections(slug).first { $0.slug == section }
            study(.quiz, course: course, section: s)
        } else {
            pendingDrop = nil
            route = [.course(slug)]
            showPopover()
        }
    }

    // MARK: - Undo (⌘Z)

    struct UndoStep {
        var name: String
        var run: @MainActor () throws -> Void
    }
    /// The last change Bindr made that can be taken back. ⌘Z in the popover runs it.
    @Published private(set) var undoStep: UndoStep?

    func setUndo(_ name: String, _ run: @escaping @MainActor () throws -> Void) {
        undoStep = UndoStep(name: name, run: run)
    }

    func undo() {
        guard let step = undoStep else { return }
        undoStep = nil
        do {
            try step.run()
            show("Undid: \(step.name).")
        } catch {
            show((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
        reload()
    }

    // MARK: - Quick Look

    /// The file Space previews: the original slides or PDF when Bindr kept it, else the note.
    func previewURL(_ m: StudyMaterial) -> URL? {
        let course = m.path.split(separator: "/").first.map(String.init) ?? ""
        if let source = m.source, let url = try? library.resolve("\(course)/\(source)"),
           FileManager.default.fileExists(atPath: url.path) { return url }
        return try? library.resolve(m.path)
    }

    func quickLook(_ m: StudyMaterial) {
        if let url = previewURL(m) { QuickLook.shared.toggle(url) }
    }

    func openOriginal(_ m: StudyMaterial) {
        let course = m.path.split(separator: "/").first.map(String.init) ?? ""
        if let source = m.source, let url = try? library.resolve("\(course)/\(source)"),
           FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.open(url)
        } else if let url = try? library.resolve(m.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func reveal(_ m: StudyMaterial) {
        if let url = try? library.resolve(m.path) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    // MARK: - Adding files

    /// Expands folders and keeps only files Bindr can read.
    func supportedFiles(in urls: [URL]) -> (files: [URL], skipped: [String]) {
        var files: [URL] = [], skipped: [String] = []
        let fm = FileManager.default
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let items = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let item = items?.nextObject() as? URL {
                    if Converter.isSupported(item) { files.append(item) }
                }
            } else if Converter.isSupported(url) {
                files.append(url)
            } else {
                skipped.append(url.lastPathComponent)
            }
        }
        return (files, skipped)
    }

    /// Files dropped on the icon or opened with Bindr: ask where they go.
    func receive(_ urls: [URL], course: String? = nil, section: String? = nil) {
        let (files, skipped) = supportedFiles(in: urls)
        if !skipped.isEmpty {
            show("Bindr can't read \(skipped.count == 1 ? "“\(skipped[0])”" : "\(skipped.count) of those files") yet.")
        }
        guard !files.isEmpty else { return }
        pendingDrop = PendingDrop(urls: files, course: course, section: section)
    }

    func chooseFiles(course: String?, section: String? = nil) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = Converter.supportedExtensions.compactMap { UTType(filenameExtension: $0) } + [.folder]
        panel.prompt = "Add"
        panel.message = "Choose course files to add to Bindr"
        setPopoverPinned(true)
        NSApp.activate()
        let response = panel.runModal()
        setPopoverPinned(false)
        showPopover()
        if response == .OK { receive(panel.urls, course: course, section: section) }
    }

    func lastSection(for course: String) -> String? {
        (UserDefaults.standard.dictionary(forKey: "lastSection") as? [String: String])?[course]
    }

    /// Where new files go when the student doesn't choose: the section they added to earlier this
    /// week, else a new "Week N". Courses organized some other way keep using their latest section.
    func autoSection(for course: String) -> SectionChoice {
        let sections = card(course)?.sections.map(\.section) ?? []
        let dates = UserDefaults.standard.dictionary(forKey: "lastSectionDate") as? [String: Date] ?? [:]
        if let last = lastSection(for: course), let section = sections.first(where: { $0.slug == last }),
           let when = dates[course], Calendar.current.isDate(when, equalTo: Date(), toGranularity: .weekOfYear) {
            return .existing(section)
        }
        let usesWeeks = sections.isEmpty || sections.contains { $0.name.lowercased().hasPrefix("week") }
        if !usesWeeks, let latest = sections.first(where: { $0.slug == lastSection(for: course) }) ?? sections.last {
            return .existing(latest)
        }
        var n = sections.count + 1
        while sections.contains(where: { $0.name == "Week \(n)" }) { n += 1 }
        return .new("Week \(n)")
    }

    func resolve(_ choice: SectionChoice, course: String) -> String? {
        switch choice {
        case .existing(let s): s.slug
        case .new(let name): createSection(course, name: name)?.slug
        }
    }

    func enqueue(_ urls: [URL], course: String, section: String) {
        var last = UserDefaults.standard.dictionary(forKey: "lastSection") as? [String: String] ?? [:]
        last[course] = section
        UserDefaults.standard.set(last, forKey: "lastSection")
        var dates = UserDefaults.standard.dictionary(forKey: "lastSectionDate") as? [String: Date] ?? [:]
        dates[course] = Date()
        UserDefaults.standard.set(dates, forKey: "lastSectionDate")
        for url in urls {
            jobs.append(ImportJob(source: url, course: course, section: section))
        }
        pendingDrop = nil
        saveJobs()
        requestNotificationPermission()
        startWorker()
    }

    private func startWorker() {
        guard worker == nil else { return }
        worker = Task {
            while let index = jobs.firstIndex(where: { $0.state == .waiting }) {
                jobs[index].state = .converting
                updateIconState()
                let job = jobs[index]
                let library = self.library
                let id = job.id
                let result = await Task.detached(priority: .utility) {
                    Result<String, Error> {
                        try Importer(library: library).importFile(job.source, course: job.course, section: job.section) { p in
                            Task { @MainActor [weak self] in self?.setProgress(id, p) }
                        }
                    }
                }.value
                finish(id, result)
            }
            worker = nil
            updateIconState()
        }
    }

    private func setProgress(_ id: UUID, _ p: Double) {
        guard let i = jobs.firstIndex(where: { $0.id == id }), jobs[i].state == .converting else { return }
        jobs[i].progress = p
        updateIconState()
    }

    private func finish(_ id: UUID, _ result: Result<String, Error>) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        let job = jobs[i]
        switch result {
        case .success:
            jobs[i].state = .done
            jobs[i].progress = 1
            let courseName = store.course(job.course)?.name ?? job.course
            let name = job.source.deletingPathExtension().lastPathComponent
            notify(title: "Ready to study", body: "“\(name)” was added to \(courseName).",
                   course: job.course, section: job.section)
            snapshot("Added “\(name)” to \(courseName)")
            flashDone()
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                self?.jobs.removeAll { $0.id == id }
            }
        case .failure(let error):
            jobs[i].state = .failed
            jobs[i].error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        saveJobs()
        reload()
        updateIconState()
    }

    func dismissJob(_ job: ImportJob) {
        jobs.removeAll { $0.id == job.id }
        saveJobs()
        updateIconState()
    }

    func retry(_ job: ImportJob) {
        guard let i = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        jobs[i].state = .waiting
        jobs[i].error = nil
        jobs[i].progress = 0
        startWorker()
    }

    private func flashDone() {
        doneFlash?.cancel()
        iconState = .done
        doneFlash = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.doneFlash = nil
            self?.updateIconState()
        }
    }

    private func updateIconState() {
        if let active = jobs.first(where: { $0.state == .converting }) {
            let waiting = jobs.filter { $0.state == .waiting }.count
            let total = Double(waiting + 1)
            iconState = .converting(active.progress / total)
        } else if jobs.contains(where: { $0.state == .waiting }) {
            iconState = .converting(0)
        } else if doneFlash != nil {
            iconState = .done
        } else if jobs.contains(where: { $0.state == .failed }) || setupError != nil {
            iconState = .attention
        } else {
            iconState = .idle
        }
    }

    // The queue survives quitting: unfinished jobs are saved to .bindr/jobs.json.
    private func saveJobs() {
        let pending = jobs.filter { $0.state == .waiting || $0.state == .converting }
        if let data = try? JSONEncoder().encode(pending) {
            try? data.write(to: library.jobsFile, options: .atomic)
        }
    }

    private func restoreJobs() {
        guard let data = try? Data(contentsOf: library.jobsFile),
              var saved = try? JSONDecoder().decode([ImportJob].self, from: data) else { return }
        saved = saved.filter { FileManager.default.fileExists(atPath: $0.source.path) }
        for i in saved.indices { saved[i].state = .waiting; saved[i].progress = 0 }
        jobs = saved
        if !saved.isEmpty { startWorker() }
    }

    // MARK: - Notifications

    private func requestNotificationPermission() {
        guard isBundledApp else { return }
        let center = UNUserNotificationCenter.current()
        UserDefaults.standard.set(true, forKey: "notificationsAsked")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "ready",
                                   actions: [UNNotificationAction(identifier: "study", title: "Study Now", options: [.foreground])],
                                   intentIdentifiers: [])
        ])
        NotificationHandler.shared.model = self
        center.delegate = NotificationHandler.shared
        Task { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
    }

    private func notify(title: String, body: String, course: String? = nil, section: String? = nil) {
        guard isBundledApp else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let course {
            content.categoryIdentifier = "ready"
            content.userInfo = ["course": course, "section": section ?? ""]
        }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - Version history

    /// Saves a snapshot of the library in the background. Snapshots run one at a time, in order.
    func snapshot(_ message: String = "Saved changes") {
        guard setupError == nil else { return }
        let history = self.history
        let previous = historyChain
        historyChain = Task.detached(priority: .utility) {
            await previous?.value
            _ = try? history.commit(message)
        }
    }

    /// Catches changes made outside the app (by the AI tutor, or in Finder) every few minutes.
    /// Watches the library: reloads a second after something changes (the AI recording an
    /// answer, a note edited in another app) and saves a version once changes have been quiet
    /// for 30 seconds. Nothing runs while the library is idle.
    private func startAutosave() {
        snapshot()
        let watcher = LibraryWatcher(root: library.root) { [weak self] change in
            self?.libraryChanged(change)
        }
        watcher.start()
        self.watcher = watcher
    }

    private func libraryChanged(_ change: LibraryWatcher.Change) {
        if change.contains(.status) { mcpStatus = MCPStatus.load(library) }
        guard change.contains(.files) else { return }
        reload()
        autosave?.cancel()
        autosave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.snapshot()
        }
    }

    func versions(of m: StudyMaterial) async -> (versions: [FileVersion], current: String?, changes: [String: LineChange]) {
        let history = self.history
        let previous = historyChain
        return await Task.detached(priority: .userInitiated) {
            await previous?.value
            _ = try? history.commit("Saved changes")
            let versions = history.versions(of: m.path)
            // Lines added and removed by each version, compared with the one before it.
            var changes: [String: LineChange] = [:]
            var older: [Substring] = []
            for version in versions.reversed() {
                let lines = (try? history.contents(of: version)).map { String(decoding: $0, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false) } ?? []
                let diff = lines.difference(from: older)
                changes[version.id] = LineChange(added: diff.insertions.count, removed: diff.removals.count)
                older = lines
            }
            return (versions, history.currentBlob(of: m.path), changes)
        }.value
    }

    /// Saves a version to a temporary file, for Quick Look.
    func previewFile(_ version: FileVersion, of m: StudyMaterial) async -> URL? {
        let history = self.history
        let data = await Task.detached { try? history.contents(of: version) }.value
        guard let data else { return nil }
        let folder = FileManager.default.temporaryDirectory.appending(path: "Bindr Versions", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = version.date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: ".")
        let url = folder.appending(path: "\(m.title) (\(stamp)).md")
        try? data.write(to: url, options: .atomic)
        return url
    }

    func preview(_ version: FileVersion) async -> String {
        let history = self.history
        return await Task.detached(priority: .userInitiated) {
            (try? history.contents(of: version)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        }.value
    }

    /// Puts back an earlier version of a note, then refreshes search and the course map.
    func restore(_ m: StudyMaterial, to version: FileVersion) async -> Bool {
        let history = self.history, library = self.library
        let previous = historyChain
        let before = (try? library.resolve(m.path)).flatMap { try? Data(contentsOf: $0) }
        let task = Task.detached(priority: .userInitiated) { () -> Result<Void, Error> in
            await previous?.value
            do {
                try history.restore(m.path, to: version)
                let url = try library.resolve(m.path)
                if let markdown = try? String(contentsOf: url, encoding: .utf8) {
                    try? SearchIndex(library: library).index(path: m.path, markdown: markdown)
                }
                if let course = m.path.split(separator: "/").first {
                    try? LibraryStore(library).regenerateIndex(String(course))
                }
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        historyChain = Task { _ = await task.value }
        let result = await task.value
        reload()
        switch result {
        case .success:
            if let before {
                setUndo("Restore “\(m.title)”") { [weak self] in
                    guard let self else { return }
                    let url = try self.library.resolve(m.path)
                    try before.write(to: url, options: .atomic)
                    if let markdown = String(data: before, encoding: .utf8) {
                        try? SearchIndex(library: self.library).index(path: m.path, markdown: markdown)
                    }
                    self.snapshot("Undid restoring “\(m.title)”")
                }
            }
            show("Restored “\(m.title)”. ⌘Z to undo.")
            return true
        case .failure(let error):
            show((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            return false
        }
    }

    // MARK: - Preferences

    func savePreferences() {
        do {
            try prefs.save(library)
            try store.regenerateAgents(preferences: prefs)
        } catch {
            show(error.localizedDescription)
        }
    }

    var launchAtLogin: Bool {
        get { isBundledApp && SMAppService.mainApp.status == .enabled }
        set {
            guard isBundledApp else { return }
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                show("Couldn't change Launch at Login: \(error.localizedDescription)")
            }
            objectWillChange.send()
        }
    }

    // MARK: - AI connections

    func isInstalled(_ app: AIApp) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) != nil
    }

    func isConfigured(_ app: AIApp) -> Bool { Connections.isConfigured(app) }

    func lastUsed(_ app: AIApp) -> Date? { mcpStatus.lastUsed(app) }

    /// The app the Study buttons open: the one used most recently, else the one the student connected.
    var studyApp: AIApp? {
        let used = AIApp.allCases.compactMap { app in lastUsed(app).map { (app, $0) } }.max { $0.1 < $1.1 }?.0
        return used ?? preferredAI ?? AIApp.allCases.first { isConfigured($0) }
    }

    func connect(_ app: AIApp) {
        guard isInstalled(app) else {
            NSWorkspace.shared.open(app.downloadURL)
            show("Install \(app.title), then click Connect again.")
            return
        }
        do {
            try Connections.connect(app, server: mcpServerURL, library: library)
            preferredAI = app
            objectWillChange.send()
            show("Connected. Restart \(app.title) to finish.")
        } catch {
            show(error.localizedDescription)
        }
    }

    /// Quits and reopens the AI app so it picks up the new server. If it's open, asks first:
    /// quitting it interrupts whatever the student is doing there.
    func restart(_ app: AIApp) {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleIdentifier)
        if !running.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Restart \(app.title)?"
            alert.informativeText = "\(app.title) will quit and open again so it can use Bindr. A reply it's still writing will stop. Your chats are kept."
            alert.addButton(withTitle: "Restart \(app.title)")
            alert.addButton(withTitle: "Not Now")
            alert.icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier)
                .map { NSWorkspace.shared.icon(forFile: $0.path) }
            setPopoverPinned(true)
            NSApp.activate()
            let answer = alert.runModal()
            setPopoverPinned(false)
            guard answer == .alertFirstButtonReturn else {
                show("Restart \(app.title) yourself when you're ready.")
                return
            }
        }
        running.forEach { $0.terminate() }
        Task {
            try? await Task.sleep(for: .seconds(running.isEmpty ? 0 : 2))
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) {
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }

    // MARK: - Studying

    /// Copies the study prompt, brings the AI app forward and tells the student to paste it.
    /// The plain Study prompt is short enough to type ("Let's study CS 101"), so the hint says so.
    func study(_ action: StudyAction, course: Course, section: CourseSection? = nil) {
        let prompt = action.prompt(courseName: course.name, course: course.slug, section: section?.name)
        copy(prompt)
        if let app = studyApp ?? AIApp.allCases.first(where: isInstalled),
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            show(action == .study ? "In \(app.title), press ⌘V and Return, or just type “study \(course.name)”."
                                  : "Prompt copied. In \(app.title), press ⌘V and Return.")
        } else {
            show("Prompt copied. Paste it into your AI chat.")
        }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: - Search

    func search(_ query: String) -> [SearchHit] {
        guard query.trimmingCharacters(in: .whitespaces).count >= 2,
              let index = try? SearchIndex(library: library) else { return [] }
        if index.chunkCount == 0, !store.allMaterialPaths().isEmpty { try? SearchIndex.rebuild(library) }
        return index.search(query, limit: 20)
    }

    func open(_ hit: SearchHit) {
        let path = hit.ref.split(separator: "#").first.map(String.init) ?? hit.ref
        if let url = try? library.resolve(path) {
            openOriginal(store.material(at: url))
        }
    }
}

/// Receives clicks on Bindr's notifications.
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationHandler()
    @MainActor weak var model: AppModel?

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let course = info["course"] as? String ?? ""
        let section = info["section"] as? String ?? ""
        let action = response.actionIdentifier
        await MainActor.run {
            model?.handleNotification(action: action, course: course, section: section)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
