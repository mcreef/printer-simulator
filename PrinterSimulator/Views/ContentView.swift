import SwiftUI

enum SidebarItem: Hashable {
    case allJobs
    case printer(UUID)
    case log
}

struct EditorRequest: Identifiable {
    let id = UUID()
    var printer: VirtualPrinter
    var isNew: Bool
}

struct ContentView: View {
    @Environment(AppStore.self) private var store
    @State private var selection: SidebarItem? = .allJobs
    @State private var selectedJobIDs: Set<PrintJob.ID> = []
    @State private var editor: EditorRequest?

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            SidebarView(selection: $selection, editor: $editor)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250)
        } content: {
            Group {
                switch selection {
                case .printer(let id):
                    if let printer = store.printer(id) {
                        JobListView(printer: printer, selection: $selectedJobIDs, editor: $editor)
                    } else {
                        ContentUnavailableView("Printer not found", systemImage: "printer")
                    }
                case .log:
                    ActivityLogView()
                default:
                    JobListView(printer: nil, selection: $selectedJobIDs, editor: $editor)
                }
            }
            .navigationSplitViewColumnWidth(min: 340, ideal: 420)
        } detail: {
            if selectedJobIDs.count == 1, let id = selectedJobIDs.first, let job = store.jobs.first(where: { $0.id == id }) {
                JobDetailView(job: job)
                    .id(job.id)
            } else if selectedJobIDs.count > 1 {
                ContentUnavailableView("\(selectedJobIDs.count) jobs selected", systemImage: "doc.on.doc")
            } else {
                ContentUnavailableView {
                    Label("No job selected", systemImage: "doc.text.magnifyingglass")
                } description: {
                    Text("Add a simulated printer to macOS and print to it from any app. The job shows up here with all its properties.")
                }
            }
        }
        .sheet(item: $editor) { request in
            PrinterEditorView(printer: request.printer, isNew: request.isNew) { saved in
                store.save(saved)
                selection = .printer(saved.id)
            }
        }
        .alert("Notice", isPresented: Binding(get: { store.alert != nil }, set: { if !$0 { store.alert = nil } })) {
            Button("OK") { store.alert = nil }
        } message: {
            Text(store.alert ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: .newPrinterRequested)) { _ in
            editor = EditorRequest(printer: PrinterTemplate.office.makePrinter(existingQueues: store.existingQueueNames), isNew: true)
        }
        .onChange(of: store.lastReceivedJobID) { _, newID in
            // Auto-select a newly received job if nothing else is selected.
            if let newID, selectedJobIDs.isEmpty { selectedJobIDs = [newID] }
        }
        .onChange(of: selection) { _, _ in selectedJobIDs = [] }
    }
}

struct ActivityLogView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        List(store.log.reversed()) { entry in
            HStack(alignment: .firstTextBaseline) {
                Text(entry.date.formatted(date: .omitted, time: .standard))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(entry.text)
                    .textSelection(.enabled)
            }
            .font(.callout)
        }
        .overlay {
            if store.log.isEmpty {
                ContentUnavailableView("No IPP requests yet", systemImage: "network",
                                       description: Text("Every request macOS sends to the simulator shows up here."))
            }
        }
        .navigationTitle("IPP Log")
    }
}
