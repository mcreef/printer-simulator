import SwiftUI

struct SidebarView: View {
    @Environment(AppStore.self) private var store
    @Binding var selection: SidebarItem?
    @Binding var editor: EditorRequest?
    @State private var printerToDelete: VirtualPrinter?

    var body: some View {
        List(selection: $selection) {
            Section {
                Label("All Jobs", systemImage: "tray.full")
                    .badge(store.jobs.count)
                    .tag(SidebarItem.allJobs)
                Label("IPP Log", systemImage: "list.bullet.rectangle")
                    .tag(SidebarItem.log)
            }
            Section("Simulated Printers") {
                ForEach(store.printers) { printer in
                    PrinterRow(printer: printer)
                        .tag(SidebarItem.printer(printer.id))
                        .contextMenu {
                            Button("Edit …") { editor = EditorRequest(printer: printer, isNew: false) }
                            Button("Duplicate") {
                                var copy = printer
                                copy.id = UUID()
                                copy.createdAt = Date()
                                copy.displayName += " " + String(localized: "Copy")
                                copy.queueName = VirtualPrinter.queueName(for: copy.displayName, existing: store.existingQueueNames)
                                editor = EditorRequest(printer: copy, isNew: true)
                            }
                            Divider()
                            Button("Delete …", role: .destructive) { printerToDelete = printer }
                        }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { ServerStatusView() }
        .toolbar {
            ToolbarItem {
                Menu {
                    ForEach(PrinterTemplate.allCases) { template in
                        Button(template.label) {
                            editor = EditorRequest(printer: template.makePrinter(existingQueues: store.existingQueueNames), isNew: true)
                        }
                    }
                } label: {
                    Label("New Printer", systemImage: "plus")
                } primaryAction: {
                    editor = EditorRequest(printer: PrinterTemplate.office.makePrinter(existingQueues: store.existingQueueNames), isNew: true)
                }
                .help("Create a new simulated printer")
            }
        }
        .confirmationDialog("Delete printer “\(printerToDelete?.displayName ?? "")”?",
                            isPresented: Binding(get: { printerToDelete != nil }, set: { if !$0 { printerToDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let p = printerToDelete {
                    if selection == .printer(p.id) { selection = .allJobs }
                    Task { await store.delete(p) }
                }
                printerToDelete = nil
            }
        } message: {
            Text("The printer is also removed from macOS if it was added there. Jobs already received are kept.")
        }
    }
}

private struct PrinterRow: View {
    @Environment(AppStore.self) private var store
    let printer: VirtualPrinter

    var body: some View {
        let registered = store.isRegistered(printer)
        HStack(spacing: 8) {
            Image(systemName: "printer.fill")
                .foregroundStyle(printer.simulatedState == .idle ? Color.accentColor : (printer.simulatedState.stopsPrinting ? .red : .orange))
            VStack(alignment: .leading, spacing: 1) {
                Text(printer.displayName)
                HStack(spacing: 4) {
                    Circle()
                        .fill(registered ? (store.needsReregistration(printer) ? Color.orange : Color.green) : Color.secondary.opacity(0.5))
                        .frame(width: 6, height: 6)
                    Text(registered ? String(localized: "in macOS") : String(localized: "not added"))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            let count = store.jobs.filter { $0.printerID == printer.id }.count
            if count > 0 {
                Text(verbatim: "\(count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ServerStatusView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(store.serverState.label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
            if case .failed = store.serverState {
                Button("Restart") { store.startServer() }
                    .controlSize(.small)
            }
        }
        .padding(10)
    }

    private var color: Color {
        switch store.serverState {
        case .running: return .green
        case .starting: return .yellow
        case .failed: return .red
        case .stopped: return .gray
        }
    }
}
