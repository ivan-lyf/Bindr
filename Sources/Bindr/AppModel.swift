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
    case settings
    case connect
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
    var id: String { course.slug }
    var fileCount: Int { sections.reduce(0) { $0 + $1.materials.count } }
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
    var closePopover: () -> Void = {}
    var setPopoverPinned: (Bool) -> Void = { _ in }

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
            return CourseCard(
                course: course, sections: sections,
                fraction: progress.fraction(knownTopics: topics.map(\.id)),
                dueToday: progress.due().count,
                openMistakes: progress.openMistakes.count,
                topicCount: topics.count,
                lastSummary: progress.lastSummary,
                lastActivity: events.last?.date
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
    func createCourse(name: String, emoji: String, color: String, examDate: Date?) -> Course? {
        do {
            let course = try store.createCourse(name: name, emoji: emoji, color: color, examDate: examDate)
            reload()
            return course
        } catch {
            show(error.localizedDescription)
            return nil
        }
    }

    func updateCourse(_ course: Course) {
        do { try store.updateCourse(course) } catch { show(error.localizedDescription) }
        reload()
    }

    func deleteCourse(_ slug: String) {
        do {
            try store.deleteCourse(slug)
            show("Moved the course to the Trash.")
        } catch { show(error.localizedDescription) }
        goHome()
        reload()
    }

    @discardableResult
    func createSection(_ course: String, name: String) -> CourseSection? {
        do {
            let s = try store.createSection(course, name: name)
            reload()
            return s
        } catch {
            show(error.localizedDescription)
            return nil
        }
    }

    func renameSection(_ section: CourseSection, to name: String) {
        try? store.renameSection(section, to: name)
        reload()
    }

    func deleteMaterial(_ m: StudyMaterial) {
        do {
            try store.deleteMaterial(m)
            show("Moved “\(m.title)” to the Trash.")
        } catch { show(error.localizedDescription) }
        reload()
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

    func enqueue(_ urls: [URL], course: String, section: String) {
        var last = UserDefaults.standard.dictionary(forKey: "lastSection") as? [String: String] ?? [:]
        last[course] = section
        UserDefaults.standard.set(last, forKey: "lastSection")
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
            notify(title: "Ready to study", body: "“\(name)” was added to \(courseName).")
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
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    private func notify(title: String, body: String) {
        guard isBundledApp else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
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

    /// Quits and reopens the AI app so it picks up the new server.
    func restart(_ app: AIApp) {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleIdentifier)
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
    func study(_ action: StudyAction, course: Course, section: CourseSection? = nil) {
        let prompt = action.prompt(courseName: course.name, course: course.slug, section: section?.name)
        copy(prompt)
        if let app = studyApp ?? AIApp.allCases.first(where: isInstalled),
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            show("Prompt copied. In \(app.title), paste (⌘V) and press Return.")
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
