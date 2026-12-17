import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class AppStore {
    enum ServerState: Equatable {
        case stopped
        case starting
        case running(UInt16)
        case failed(String)

        var label: String {
            switch self {
            case .stopped: return String(localized: "Server stopped")
            case .starting: return String(localized: "Server starting …")
            case .running(let port): return String(localized: "IPP server running on 127.0.0.1:\(String(port))")
            case .failed(let msg): return String(localized: "Server error: \(msg)")
            }
        }
    }

    struct LogEntry: Identifiable {
        let id = UUID()
        let date = Date()
        let text: String
    }

    var printers: [VirtualPrinter] = []
    var jobs: [PrintJob] = []
    /// CUPS queue name → device URI of all queues known to macOS.
    var cupsQueues: [String: String] = [:]
    var serverState: ServerState = .stopped
    var busyPrinters: Set<UUID> = []
    var messages: [UUID: String] = [:]
    var log: [LogEntry] = []
    var alert: String?
    var lastReceivedJobID: Int?

    var port: UInt16 {
        didSet { UserDefaults.standard.set(Int(port), forKey: "serverPort") }
    }

    @ObservationIgnored let supportDirectory: URL
    @ObservationIgnored let jobsDirectory: URL
    @ObservationIgnored private let service: IPPService
    @ObservationIgnored private var server: HTTPServer!
    @ObservationIgnored private var timer: Timer?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let base = appSupport.appendingPathComponent("PrinterSimulator", isDirectory: true)
        // Migrate data from the pre-release name.
        let legacy = appSupport.appendingPathComponent("DruckerSimulator", isDirectory: true)
        if !FileManager.default.fileExists(atPath: base.path), FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.moveItem(at: legacy, to: base)
        }
        supportDirectory = base
        jobsDirectory = base.appendingPathComponent("Jobs", isDirectory: true)
        try? FileManager.default.createDirectory(at: jobsDirectory, withIntermediateDirectories: true)

        let storedPort = UserDefaults.standard.integer(forKey: "serverPort")
        let initialPort = (1024 ... 65535).contains(storedPort) ? UInt16(storedPort) : 8631

        var loadedPrinters = Self.load([VirtualPrinter].self, from: base.appendingPathComponent("printers.json")) ?? []
        var loadedJobs = Self.load([PrintJob].self, from: base.appendingPathComponent("jobs.json")) ?? []
        if loadedPrinters.isEmpty {
            loadedPrinters = [PrinterTemplate.office.makePrinter(existingQueues: [])]
        }
        // Jobs that were still running when the app quit are considered finished.
        for i in loadedJobs.indices where !loadedJobs[i].state.isFinal { loadedJobs[i].state = .aborted }

        let nextID = (loadedJobs.map(\.id).max() ?? 0) + 1
        let service = IPPService(jobsDirectory: jobsDirectory, nextJobID: nextID, port: initialPort)
        service.update(printers: loadedPrinters, port: initialPort)
        self.service = service
        self.port = initialPort
        self.printers = loadedPrinters
        self.jobs = loadedJobs

        service.onJobReceived = { [weak self] job in
            Task { @MainActor in self?.received(job) }
        }
        service.onJobStateChange = { [weak self] id, state in
            Task { @MainActor in self?.jobStateChanged(id, state) }
        }
        service.onRequest = { [weak self] text in
            Task { @MainActor in self?.appendLog(text) }
        }
        server = HTTPServer { [service] request in service.handle(request) }
        server.onStateChange = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .stopped: self?.serverState = .stopped
                case .starting: self?.serverState = .starting
                case .running(let p): self?.serverState = .running(p)
                case .failed(let m): self?.serverState = .failed(m)
                }
            }
        }
        savePrinters()
        startServer()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [service] _ in service.tick() }
        Task { await refreshCUPSQueues() }
    }

    // MARK: - Server

    func startServer() {
        service.update(printers: printers, port: port)
        server.start(port: port)
    }

    func changePort(_ newPort: UInt16) {
        guard newPort != port else { return }
        port = newPort
        startServer()
    }

    private func appendLog(_ text: String) {
        log.append(LogEntry(text: text))
        if log.count > 500 { log.removeFirst(log.count - 500) }
    }

    // MARK: - Printers

    func printer(_ id: UUID) -> VirtualPrinter? { printers.first { $0.id == id } }

    var existingQueueNames: Set<String> { Set(printers.map(\.queueName)) }

    func save(_ printer: VirtualPrinter) {
        if let i = printers.firstIndex(where: { $0.id == printer.id }) {
            printers[i] = printer
        } else {
            printers.append(printer)
        }
        printersChanged()
    }

    func setSimulatedState(_ state: SimulatedState, for id: UUID) {
        guard let i = printers.firstIndex(where: { $0.id == id }) else { return }
        printers[i].simulatedState = state
        printersChanged()
    }

    func delete(_ printer: VirtualPrinter) async {
        if isRegistered(printer) {
            do { try await CUPSManager.remove(queue: printer.queueName) } catch { alert = error.localizedDescription }
        }
        printers.removeAll { $0.id == printer.id }
        printersChanged()
        await refreshCUPSQueues()
    }

    private func printersChanged() {
        service.update(printers: printers, port: port)
        savePrinters()
    }

    // MARK: - CUPS

    func refreshCUPSQueues() async {
        cupsQueues = await CUPSManager.deviceURIs()
    }

    func isRegistered(_ p: VirtualPrinter) -> Bool { cupsQueues[p.queueName] != nil }

    /// True if the queue exists but points to a different URI (e.g. after a port change).
    func needsReregistration(_ p: VirtualPrinter) -> Bool {
        guard let uri = cupsQueues[p.queueName] else { return false }
        return uri != p.deviceURI(port: port)
    }

    func register(_ p: VirtualPrinter) async {
        guard case .running = serverState else {
            alert = String(localized: "The IPP server is not running. macOS needs to query the printer while adding it.")
            return
        }
        busyPrinters.insert(p.id)
        defer { busyPrinters.remove(p.id) }
        messages[p.id] = String(localized: "Adding to macOS …")
        do {
            let info = try await CUPSManager.install(p, port: port, ppdDirectory: supportDirectory.appendingPathComponent("PPD"))
            messages[p.id] = info
        } catch {
            messages[p.id] = nil
            alert = String(localized: "The printer could not be added:\n\(error.localizedDescription)")
        }
        await refreshCUPSQueues()
    }

    func unregister(_ p: VirtualPrinter) async {
        busyPrinters.insert(p.id)
        defer { busyPrinters.remove(p.id) }
        do {
            try await CUPSManager.remove(queue: p.queueName)
            messages[p.id] = String(localized: "Removed from macOS.")
        } catch {
            alert = error.localizedDescription
        }
        await refreshCUPSQueues()
    }

    func printTestPage(_ p: VirtualPrinter) async {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Testseite-\(p.queueName).pdf")
        do {
            try TestPage.render(for: p, to: url)
            let out = try await CUPSManager.printFile(url, queue: p.queueName, title: String(localized: "Test page \(p.displayName)"),
                                                      options: ["media": p.defaultMedia])
            messages[p.id] = out.isEmpty ? String(localized: "Test page sent.") : out
        } catch {
            alert = error.localizedDescription
        }
    }

    func printFile(_ url: URL, on p: VirtualPrinter) async {
        do {
            let out = try await CUPSManager.printFile(url, queue: p.queueName, title: url.lastPathComponent)
            messages[p.id] = out.isEmpty ? String(localized: "File sent.") : out
        } catch {
            alert = error.localizedDescription
        }
    }

    func openPrinterSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Print-Scanner-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Jobs

    private func received(_ job: PrintJob) {
        jobs.insert(job, at: 0)
        lastReceivedJobID = job.id
        saveJobs()
    }

    private func jobStateChanged(_ id: Int, _ state: JobState) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].state = state
        saveJobs()
    }

    func documentURL(for job: PrintJob) -> URL? {
        job.documentFile.map { jobsDirectory.appendingPathComponent($0) }
    }

    func delete(jobs toDelete: [PrintJob]) {
        let ids = Set(toDelete.map(\.id))
        for job in toDelete {
            if let url = documentURL(for: job) { try? FileManager.default.removeItem(at: url) }
        }
        jobs.removeAll { ids.contains($0.id) }
        saveJobs()
    }

    // MARK: - Persistence

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, to name: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(value) {
            try? data.write(to: supportDirectory.appendingPathComponent(name), options: .atomic)
        }
    }

    private func savePrinters() { write(printers, to: "printers.json") }
    private func saveJobs() { write(jobs, to: "jobs.json") }
}
