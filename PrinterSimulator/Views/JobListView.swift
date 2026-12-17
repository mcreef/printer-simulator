import SwiftUI
import UniformTypeIdentifiers

struct JobListView: View {
    @Environment(AppStore.self) private var store
    let printer: VirtualPrinter?
    @Binding var selection: Set<PrintJob.ID>
    @Binding var editor: EditorRequest?

    private var jobs: [PrintJob] {
        guard let printer else { return store.jobs }
        return store.jobs.filter { $0.printerID == printer.id }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let printer {
                PrinterHeaderView(printer: printer, editor: $editor)
                Divider()
            }
            List(selection: $selection) {
                ForEach(jobs) { job in
                    JobRow(job: job, showPrinter: printer == nil)
                        .tag(job.id)
                }
            }
            .contextMenu(forSelectionType: PrintJob.ID.self) { ids in
                if !ids.isEmpty {
                    Button("Delete", role: .destructive) { deleteJobs(ids) }
                }
            }
            .onDeleteCommand { deleteJobs(selection) }
            .overlay {
                if jobs.isEmpty {
                    ContentUnavailableView {
                        Label("No jobs yet", systemImage: "tray")
                    } description: {
                        if let printer {
                            Text("Print from any app to “\(printer.displayName)” or send a test page.")
                        } else {
                            Text("Print jobs sent to simulated printers appear here.")
                        }
                    }
                }
            }
        }
        .navigationTitle(printer?.displayName ?? String(localized: "All Jobs"))
        .toolbar {
            ToolbarItem {
                Button {
                    deleteJobs(Set(jobs.map(\.id)))
                } label: {
                    Label("Delete All Jobs", systemImage: "trash")
                }
                .disabled(jobs.isEmpty)
                .help("Delete all jobs shown")
            }
        }
    }

    private func deleteJobs(_ ids: Set<PrintJob.ID>) {
        store.delete(jobs: store.jobs.filter { ids.contains($0.id) })
        selection.subtract(ids)
    }
}

private struct JobRow: View {
    let job: PrintJob
    let showPrinter: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(job.title)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    Spacer()
                    Text(job.receivedAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(job.paperSummary)
                    .font(.callout)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Label(job.state.label, systemImage: job.state.symbol)
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(job.state == .completed ? Color.secondary : (job.state.isFinal ? .red : .orange))
                    if !job.optionsSummary.isEmpty { Text("· \(job.optionsSummary)") }
                    if showPrinter { Text("· \(job.printerName)") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
    }

    private var icon: String {
        switch job.documentFormat {
        case "application/pdf": return "doc.richtext"
        case "image/jpeg", "image/png": return "photo"
        case "image/pwg-raster", "image/urf": return "square.grid.3x3"
        default: return "doc"
        }
    }
}

struct PrinterHeaderView: View {
    @Environment(AppStore.self) private var store
    let printer: VirtualPrinter
    @Binding var editor: EditorRequest?
    @State private var showFileImporter = false

    var body: some View {
        let registered = store.isRegistered(printer)
        let busy = store.busyPrinters.contains(printer.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(printer.makeAndModel)
                        .font(.headline)
                    Text(printer.capabilitySummary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(printer.deviceURI(port: store.port))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer()
                Button {
                    editor = EditorRequest(printer: printer, isNew: false)
                } label: {
                    Label("Edit", systemImage: "slider.horizontal.3")
                }
            }

            HStack(spacing: 8) {
                if registered {
                    Menu {
                        Button("Update in macOS (reload capabilities)") { Task { await store.register(printer) } }
                        Button("Remove from macOS", role: .destructive) { Task { await store.unregister(printer) } }
                        Divider()
                        Button("Open Printer Settings") { store.openPrinterSettings() }
                    } label: {
                        if store.needsReregistration(printer) {
                            Label("URI outdated", systemImage: "exclamationmark.triangle.fill")
                        } else {
                            Label("Added to macOS", systemImage: "checkmark.circle.fill")
                        }
                    }
                    .fixedSize()
                } else {
                    Button {
                        Task { await store.register(printer) }
                    } label: {
                        Label("Add to macOS", systemImage: "plus.circle")
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button {
                    Task { await store.printTestPage(printer) }
                } label: {
                    Label("Test Page", systemImage: "doc.text")
                }
                .fixedSize()
                .disabled(!registered)

                Button {
                    showFileImporter = true
                } label: {
                    Label("File …", systemImage: "doc.badge.arrow.up")
                }
                .fixedSize()
                .help("Print a file on this printer")
                .disabled(!registered)

                if busy { ProgressView().controlSize(.small) }
                Spacer()
            }

            HStack {
                Picker("Simulated state", selection: Binding(
                    get: { printer.simulatedState },
                    set: { store.setSimulatedState($0, for: printer.id) }
                )) {
                    ForEach(SimulatedState.allCases) { state in
                        Label(state.label, systemImage: state.symbol).tag(state)
                    }
                }
                .fixedSize()
                if printer.processingSeconds > 0 {
                    Text("Processing: \(Int(printer.processingSeconds)) s")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let message = store.messages[printer.id] {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if store.needsReregistration(printer) {
                Text("The macOS queue points to \(store.cupsQueues[printer.queueName] ?? "?"). Choose “Update in macOS”.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(14)
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.pdf, .image, .plainText, .data]) { result in
            if case .success(let url) = result {
                Task {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    await store.printFile(url, on: printer)
                }
            }
        }
    }
}
