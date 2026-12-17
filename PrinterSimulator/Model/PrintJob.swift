import Foundation

enum JobState: String, Codable {
    case pending, processing, stopped, canceled, aborted, completed

    var ippValue: Int {
        switch self {
        case .pending: return 3
        case .processing: return 5
        case .stopped: return 6
        case .canceled: return 7
        case .aborted: return 8
        case .completed: return 9
        }
    }

    var reason: String {
        switch self {
        case .pending: return "job-incoming"
        case .processing: return "job-printing"
        case .stopped: return "printer-stopped"
        case .canceled: return "job-canceled-by-user"
        case .aborted: return "aborted-by-system"
        case .completed: return "job-completed-successfully"
        }
    }

    var label: String {
        switch self {
        case .pending: return String(localized: "Waiting for data")
        case .processing: return String(localized: "Printing")
        case .stopped: return String(localized: "Stopped")
        case .canceled: return String(localized: "Canceled")
        case .aborted: return String(localized: "Failed")
        case .completed: return String(localized: "Completed")
        }
    }

    /// Fixed English text for the IPP `job-state-message` attribute.
    var ippMessage: String {
        switch self {
        case .pending: return "Waiting for data"
        case .processing: return "Printing"
        case .stopped: return "Stopped"
        case .canceled: return "Canceled"
        case .aborted: return "Aborted"
        case .completed: return "Completed"
        }
    }

    var symbol: String {
        switch self {
        case .pending: return "hourglass"
        case .processing: return "printer.dotmatrix"
        case .stopped: return "exclamationmark.octagon"
        case .canceled: return "xmark.circle"
        case .aborted: return "exclamationmark.triangle"
        case .completed: return "checkmark.circle"
        }
    }

    var isFinal: Bool { self == .canceled || self == .aborted || self == .completed }
}

struct JobProperty: Codable, Hashable, Identifiable {
    var section: String
    var label: String
    var value: String
    /// The IPP attribute the value came from, if any.
    var source: String?
    var id: String { section + "|" + label }
}

struct RawAttribute: Codable, Hashable, Identifiable {
    var id: Int
    var group: String
    var name: String
    var syntax: String
    var value: String
}

struct PrintJob: Codable, Hashable, Identifiable {
    var id: Int
    var printerID: UUID
    var printerName: String
    var queueName: String
    var receivedAt: Date
    var title: String
    var user: String
    var operation: String
    var userAgent: String
    var documentFormat: String
    var documentFile: String?
    var documentSize: Int
    var pageCount: Int?
    var paperSummary: String
    var optionsSummary: String
    var state: JobState
    var properties: [JobProperty]
    var rawAttributes: [RawAttribute]

    var sections: [String] {
        var seen: [String] = []
        for p in properties where !seen.contains(p.section) { seen.append(p.section) }
        return seen
    }
}
