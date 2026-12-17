import Foundation

/// Implements the IPP printer side for all virtual printers. Thread-safe; called on the HTTP server queue.
final class IPPService: @unchecked Sendable {
    private struct RuntimeJob {
        let id: Int
        let printerID: UUID
        let queue: String
        var name: String
        var user: String
        let created: Date
        var processingUntil: Date
        var state: JobState
        var reportedState: JobState
        var pages: Int?
        var createGroups: [IPPAttributeGroup]
        var userAgent: String
    }

    private let lock = NSLock()
    private var printers: [String: VirtualPrinter] = [:]
    private var jobs: [Int: RuntimeJob] = [:]
    private var nextJobID: Int
    private var port: UInt16
    private let startDate = Date()
    let jobsDirectory: URL

    /// Called (off the main thread) when a document was received and analyzed.
    var onJobReceived: ((PrintJob) -> Void)?
    /// Called (off the main thread) when a job changes state.
    var onJobStateChange: ((Int, JobState) -> Void)?
    /// Called (off the main thread) for every IPP request (for the activity log).
    var onRequest: ((String) -> Void)?

    init(jobsDirectory: URL, nextJobID: Int, port: UInt16) {
        self.jobsDirectory = jobsDirectory
        self.nextJobID = nextJobID
        self.port = port
    }

    func update(printers list: [VirtualPrinter], port: UInt16) {
        lock.withLock {
            printers = Dictionary(list.map { ($0.queueName.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
            self.port = port
        }
        tick()
    }

    // MARK: - HTTP entry point

    func handle(_ request: HTTPRequest) -> HTTPResponse {
        if request.method == "GET" || request.method == "HEAD" {
            if request.path.hasPrefix("/icon"), let icon = PrinterIcon.png {
                return HTTPResponse(status: 200, reason: "OK", contentType: "image/png", body: icon)
            }
            return .html(statusPage())
        }
        guard request.method == "POST" else { return .error(405, "Method Not Allowed") }

        let parsed: (message: IPPMessage, bodyOffset: Int)
        do {
            parsed = try IPPParser.parse(request.body)
        } catch {
            onRequest?(String(localized: "Invalid IPP request: \(error.localizedDescription)"))
            return .error(400, "Bad Request")
        }
        let document = parsed.bodyOffset < request.body.count ? Array(request.body[parsed.bodyOffset...]) : []
        let response = process(parsed.message, document: document, path: request.path,
                               userAgent: request.headers["user-agent"] ?? "")
        return .ipp(IPPEncoder.encode(response))
    }

    // MARK: - Dispatch

    private func process(_ msg: IPPMessage, document: [UInt8], path: String, userAgent: String) -> IPPMessage {
        guard (1 ... 2).contains(msg.versionMajor) else {
            return respond(msg, IPPStatus.versionNotSupported, "IPP version not supported")
        }
        guard msg.requestID > 0 else {
            return respond(msg, IPPStatus.badRequest, "request-id must be greater than 0")
        }
        let op = msg.operationAttributes
        guard op.first?.name == "attributes-charset", op.dropFirst().first?.name == "attributes-natural-language" else {
            return respond(msg, IPPStatus.badRequest, "attributes-charset and attributes-natural-language are required")
        }
        guard op["printer-uri"] != nil || op["job-uri"] != nil else {
            return respond(msg, IPPStatus.badRequest, "printer-uri is required")
        }
        guard let printer = resolvePrinter(path: path, message: msg) else {
            onRequest?(String(localized: "\(IPPOperation.name(msg.code)) for unknown printer (\(path))"))
            return respond(msg, IPPStatus.notFound, "Printer not found")
        }
        onRequest?("\(printer.queueName): \(IPPOperation.name(msg.code))")

        switch msg.code {
        case IPPOperation.getPrinterAttributes:
            let requested = msg.operationAttributes["requested-attributes"]?.values.compactMap(\.stringValue) ?? []
            let attrs = PrinterAttributes.filter(PrinterAttributes.build(context(for: printer)), requested: requested)
            return respond(msg, IPPStatus.ok, groups: [IPPAttributeGroup(tag: IPPTag.printerGroup, attributes: attrs)])

        case IPPOperation.validateJob:
            guard printer.simulatedState.acceptsJobs else { return notAccepting(msg) }
            return respond(msg, IPPStatus.ok)

        case IPPOperation.printJob:
            guard printer.simulatedState.acceptsJobs else { return notAccepting(msg) }
            let job = createRuntimeJob(printer: printer, msg: msg, userAgent: userAgent, awaitingDocument: false)
            deliver(jobID: job.id, printer: printer, groups: requestGroups(msg), document: document, operation: "Print-Job", userAgent: userAgent)
            return respond(msg, IPPStatus.ok, groups: [jobGroup(job.id)])

        case IPPOperation.createJob:
            guard printer.simulatedState.acceptsJobs else { return notAccepting(msg) }
            let job = createRuntimeJob(printer: printer, msg: msg, userAgent: userAgent, awaitingDocument: true)
            return respond(msg, IPPStatus.ok, groups: [jobGroup(job.id)])

        case IPPOperation.sendDocument:
            guard let id = msg.operationAttributes["job-id"]?.first?.intValue,
                  let job = lock.withLock({ jobs[id] }) else {
                return respond(msg, IPPStatus.notFound, "Job not found")
            }
            guard job.state == .pending else {
                return respond(msg, IPPStatus.notPossible, "Job does not accept further documents")
            }
            let groups = job.createGroups + requestGroups(msg)
            guard let lastDocument = msg.operationAttributes["last-document"]?.first?.boolValue else {
                return respond(msg, IPPStatus.badRequest, "last-document is required")
            }
            if !document.isEmpty || lastDocument {
                startProcessing(id, printer: printer)
                deliver(jobID: id, printer: printer, groups: groups, document: document,
                        operation: "Create-Job + Send-Document", userAgent: userAgent)
            }
            return respond(msg, IPPStatus.ok, groups: [jobGroup(id)])

        case IPPOperation.closeJob:
            guard let id = msg.operationAttributes["job-id"]?.first?.intValue, lock.withLock({ jobs[id] }) != nil else {
                return respond(msg, IPPStatus.notFound, "Job not found")
            }
            lock.withLock {
                if jobs[id]?.state == .pending { jobs[id]?.state = .aborted }
            }
            tick()
            return respond(msg, IPPStatus.ok)

        case IPPOperation.cancelJob:
            guard let id = msg.operationAttributes["job-id"]?.first?.intValue ?? jobID(fromURI: msg.operationAttributes["job-uri"]?.first?.stringValue),
                  let job = lock.withLock({ jobs[id] }) else {
                return respond(msg, IPPStatus.notFound, "Job not found")
            }
            if job.state.isFinal {
                return respond(msg, IPPStatus.notPossible, "Job is already finished")
            }
            lock.withLock { jobs[id]?.state = .canceled }
            tick()
            return respond(msg, IPPStatus.ok)

        case IPPOperation.cancelMyJobs:
            lock.withLock {
                for (id, job) in jobs where job.queue == printer.queueName && !job.state.isFinal {
                    jobs[id]?.state = .canceled
                }
            }
            tick()
            return respond(msg, IPPStatus.ok)

        case IPPOperation.getJobAttributes:
            tick()
            guard let id = msg.operationAttributes["job-id"]?.first?.intValue ?? jobID(fromURI: msg.operationAttributes["job-uri"]?.first?.stringValue),
                  lock.withLock({ jobs[id] }) != nil else {
                return respond(msg, IPPStatus.notFound, "Job not found")
            }
            return respond(msg, IPPStatus.ok, groups: [jobGroup(id, full: true)])

        case IPPOperation.getJobs:
            tick()
            let which = msg.operationAttributes["which-jobs"]?.first?.stringValue ?? "not-completed"
            let ids = lock.withLock {
                jobs.values.filter { job in
                    guard job.queue == printer.queueName else { return false }
                    switch which {
                    case "completed": return job.state.isFinal
                    case "all": return true
                    default: return !job.state.isFinal
                    }
                }.map(\.id).sorted()
            }
            let requested = Set(msg.operationAttributes["requested-attributes"]?.values.compactMap(\.stringValue) ?? ["job-id", "job-uri"])
            let groups = ids.map { id -> IPPAttributeGroup in
                var g = jobGroup(id, full: true)
                if !requested.contains("all") && !requested.contains("job-description") && !requested.contains("job-status") {
                    g.attributes = g.attributes.filter { requested.contains($0.name) }
                }
                return g
            }
            return respond(msg, IPPStatus.ok, groups: groups)

        case IPPOperation.identifyPrinter:
            NSSound.beepSafely()
            return respond(msg, IPPStatus.ok)

        default:
            return respond(msg, IPPStatus.operationNotSupported, "Operation not supported")
        }
    }

    // MARK: - Jobs

    private func requestGroups(_ msg: IPPMessage) -> [IPPAttributeGroup] {
        msg.groups.filter { $0.tag == IPPTag.operationGroup || $0.tag == IPPTag.jobGroup || $0.tag == IPPTag.documentGroup }
    }

    private func createRuntimeJob(printer: VirtualPrinter, msg: IPPMessage, userAgent: String, awaitingDocument: Bool) -> RuntimeJob {
        lock.withLock {
            let id = nextJobID
            nextJobID += 1
            let now = Date()
            let job = RuntimeJob(
                id: id, printerID: printer.id, queue: printer.queueName,
                name: msg.operationAttributes["job-name"]?.first?.stringValue ?? String(localized: "Untitled"),
                user: msg.operationAttributes["requesting-user-name"]?.first?.stringValue ?? String(localized: "unknown"),
                created: now,
                processingUntil: now.addingTimeInterval(printer.processingSeconds),
                state: awaitingDocument ? .pending : .processing,
                reportedState: awaitingDocument ? .pending : .processing,
                pages: nil,
                createGroups: awaitingDocument ? requestGroups(msg) : [],
                userAgent: userAgent)
            jobs[id] = job
            return job
        }
    }

    private func startProcessing(_ id: Int, printer: VirtualPrinter) {
        lock.withLock {
            jobs[id]?.state = .processing
            jobs[id]?.processingUntil = Date().addingTimeInterval(printer.processingSeconds)
        }
    }

    private func deliver(jobID: Int, printer: VirtualPrinter, groups: [IPPAttributeGroup], document: [UInt8], operation: String, userAgent: String) {
        let declared = groups.flatMap(\.attributes).last { $0.name == "document-format" }?.first?.stringValue
        let format = JobAnalyzer.detectFormat(declared: declared, data: document)
        var fileName: String?
        if !document.isEmpty {
            let name = String(format: "job-%05d.%@", jobID, JobAnalyzer.fileExtension(for: format))
            do {
                try FileManager.default.createDirectory(at: jobsDirectory, withIntermediateDirectories: true)
                try Data(document).write(to: jobsDirectory.appendingPathComponent(name))
                fileName = name
            } catch {
                onRequest?(String(localized: "Could not save document: \(error.localizedDescription)"))
            }
        }
        var job = JobAnalyzer.analyze(.init(jobID: jobID, printer: printer, operation: operation, userAgent: userAgent,
                                            groups: groups, document: document, documentFile: fileName))
        lock.withLock {
            jobs[jobID]?.pages = job.pageCount
            jobs[jobID]?.name = job.title
        }
        let changes = evaluateStates()
        job.state = lock.withLock { jobs[jobID]?.state ?? .completed }
        lock.withLock { jobs[jobID]?.reportedState = job.state }
        onJobReceived?(job)
        report(changes.filter { $0.0 != jobID })
    }

    /// Re-evaluates time/state based job transitions and reports changes.
    func tick() {
        report(evaluateStates())
    }

    private func report(_ changes: [(Int, JobState)]) {
        for (id, state) in changes { onJobStateChange?(id, state) }
    }

    private func evaluateStates() -> [(Int, JobState)] {
        lock.withLock {
            var changes: [(Int, JobState)] = []
            let now = Date()
            for (id, var job) in jobs {
                if job.state == .processing || job.state == .stopped {
                    let printer = printers[job.queue.lowercased()]
                    if printer?.simulatedState.stopsPrinting == true {
                        job.state = .stopped
                    } else if now >= job.processingUntil {
                        job.state = .completed
                    } else {
                        job.state = .processing
                    }
                }
                if job.state != job.reportedState {
                    job.reportedState = job.state
                    changes.append((id, job.state))
                }
                jobs[id] = job
            }
            return changes
        }
    }

    // MARK: - Helpers

    private func resolvePrinter(path: String, message: IPPMessage) -> VirtualPrinter? {
        func queue(fromPath p: String) -> String? {
            let parts = p.split(separator: "?").first.map { $0.split(separator: "/") } ?? []
            guard parts.count >= 3, parts[0] == "ipp", parts[1] == "print" else { return nil }
            return String(parts[2]).removingPercentEncoding
        }
        var candidates: [String] = []
        if let q = queue(fromPath: path) { candidates.append(q) }
        for key in ["printer-uri", "job-uri"] {
            if let uri = message.operationAttributes[key]?.first?.stringValue,
               let p = URLComponents(string: uri)?.path, let q = queue(fromPath: p) {
                candidates.append(q)
            }
        }
        return lock.withLock {
            for c in candidates { if let p = printers[c.lowercased()] { return p } }
            // Fall back to the only printer when there is exactly one (e.g. "ipp://127.0.0.1:8631/").
            if candidates.isEmpty, printers.count == 1 { return printers.values.first }
            return nil
        }
    }

    private func jobID(fromURI uri: String?) -> Int? {
        guard let uri, let last = uri.split(separator: "/").last else { return nil }
        return Int(last)
    }

    private func context(for printer: VirtualPrinter) -> PrinterAttributes.Context {
        tick()
        return lock.withLock {
            let active = jobs.values.filter { $0.queue == printer.queueName && !$0.state.isFinal }
            var state = printer.simulatedState.stopsPrinting ? 5 : 3
            let reasons = printer.simulatedState.reasons
            if state == 3, active.contains(where: { $0.state == .processing }) { state = 4 }
            return PrinterAttributes.Context(printer: printer, port: port, state: state, reasons: reasons,
                                             queuedJobs: active.count,
                                             upTime: Int(Date().timeIntervalSince(startDate)) + 1,
                                             startDate: startDate)
        }
    }

    private func jobGroup(_ id: Int, full: Bool = false) -> IPPAttributeGroup {
        lock.withLock {
            guard let job = jobs[id] else { return IPPAttributeGroup(tag: IPPTag.jobGroup) }
            let printerURI = "ipp://127.0.0.1:\(port)/ipp/print/\(job.queue)"
            var attrs: [IPPAttribute] = [
                .integer("job-id", id),
                .uri("job-uri", "\(printerURI)/\(id)"),
                .enumeration("job-state", job.state.ippValue),
                .keyword("job-state-reasons", job.state.reason),
                .text("job-state-message", job.state.ippMessage),
            ]
            if full {
                let upTime = Int(job.created.timeIntervalSince(startDate)) + 1
                attrs += [
                    .uri("job-printer-uri", printerURI),
                    .nameValue("job-name", [job.name]),
                    .nameValue("job-originating-user-name", [job.user]),
                    .integer("job-printer-up-time", Int(Date().timeIntervalSince(startDate)) + 1),
                    .integer("time-at-creation", upTime),
                    .integer("time-at-processing", upTime),
                    job.state.isFinal ? .integer("time-at-completed", Int(Date().timeIntervalSince(startDate)) + 1) : .noValue("time-at-completed"),
                    .integer("job-impressions-completed", job.state == .completed ? (job.pages ?? 1) : 0),
                    .integer("job-media-sheets-completed", job.state == .completed ? (job.pages ?? 1) : 0),
                ]
            }
            return IPPAttributeGroup(tag: IPPTag.jobGroup, attributes: attrs)
        }
    }

    private func notAccepting(_ msg: IPPMessage) -> IPPMessage {
        respond(msg, IPPStatus.notAcceptingJobs, "Printer is not accepting jobs (simulated)")
    }

    private func respond(_ request: IPPMessage, _ status: UInt16, _ message: String? = nil, groups: [IPPAttributeGroup] = []) -> IPPMessage {
        var op = IPPAttributeGroup(tag: IPPTag.operationGroup, attributes: [
            .charset("attributes-charset", ["utf-8"]),
            .language("attributes-natural-language", ["en"]),
        ])
        if let message { op.attributes.append(.text("status-message", message)) }
        return IPPMessage(versionMajor: min(request.versionMajor, 2),
                          versionMinor: request.versionMajor >= 2 ? 0 : request.versionMinor,
                          code: status, requestID: request.requestID, groups: [op] + groups)
    }

    private func statusPage() -> String {
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        let list = lock.withLock { printers.values.sorted { $0.displayName < $1.displayName } }
        let rows = list.map { "<li><b>\(escape($0.displayName))</b> – <code>\(escape($0.deviceURI(port: port)))</code></li>" }.joined()
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8"><title>Printer Simulator</title></head>
        <body style="font-family: -apple-system, sans-serif"><h1>Printer Simulator</h1>
        <p>The IPP server is running. Simulated printers:</p><ul>\(rows)</ul></body></html>
        """
    }
}

import AppKit

private extension NSSound {
    static func beepSafely() {
        DispatchQueue.main.async { NSSound.beep() }
    }
}
