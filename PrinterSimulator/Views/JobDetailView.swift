import PDFKit
import SwiftUI

struct JobDetailView: View {
    @Environment(AppStore.self) private var store
    let job: PrintJob

    enum Tab: String, CaseIterable, Identifiable {
        case properties, preview, raw
        var id: Self { self }

        var title: LocalizedStringKey {
            switch self {
            case .properties: return "Properties"
            case .preview: return "Preview"
            case .raw: return "IPP Attributes"
            }
        }
    }

    @State private var tab: Tab = .properties

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding([.horizontal, .top], 16)
                .padding(.bottom, 10)
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            Divider()
            switch tab {
            case .properties: JobPropertiesView(job: job)
            case .preview: DocumentPreview(job: job, url: store.documentURL(for: job))
            case .raw: RawAttributesView(job: job)
            }
        }
        .navigationTitle(job.title)
    }

    private func documentButtons(_ url: URL) -> some View {
        HStack {
            Button {
                NSWorkspace.shared.open(url)
            } label: {
                Label("Open", systemImage: "arrow.up.forward.app")
            }
            .help("Open document")
            .fixedSize()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: {
                Label("Show in Finder", systemImage: "folder")
            }
            .help("Show in Finder")
            .fixedSize()
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(job.title)
                    .font(.title2.bold())
                    .lineLimit(2)
                    .textSelection(.enabled)
                Text("Job #\(String(job.id)) · \(job.printerName) · \(job.receivedAt.formatted(date: .abbreviated, time: .standard))")
                    .foregroundStyle(.secondary)
                Label(job.state.label, systemImage: job.state.symbol)
                    .font(.callout)
                    .foregroundStyle(job.state == .completed ? .green : (job.state.isFinal ? .red : .orange))
            }
            Spacer()
            if let url = store.documentURL(for: job) {
                ViewThatFits(in: .horizontal) {
                    documentButtons(url).labelStyle(.titleAndIcon)
                    documentButtons(url).labelStyle(.iconOnly)
                }
            }
        }
    }
}

private struct JobPropertiesView: View {
    let job: PrintJob

    var body: some View {
        Form {
            ForEach(job.sections, id: \.self) { section in
                Section(section) {
                    ForEach(job.properties.filter { $0.section == section }) { property in
                        LabeledContent {
                            Text(property.value)
                                .foregroundStyle(property.value.hasPrefix(JobAnalyzer.notSpecified) || property.value.hasPrefix("nicht angegeben") ? .secondary : .primary)
                                .textSelection(.enabled)
                                .multilineTextAlignment(.trailing)
                        } label: {
                            Text(property.label)
                            if let source = property.source {
                                Text(source)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct RawAttributesView: View {
    let job: PrintJob
    @State private var filter = ""

    private var rows: [RawAttribute] {
        guard !filter.isEmpty else { return job.rawAttributes }
        return job.rawAttributes.filter {
            $0.name.localizedCaseInsensitiveContains(filter) || $0.value.localizedCaseInsensitiveContains(filter)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Table(rows) {
                TableColumn("Group", value: \.group).width(min: 60, ideal: 70, max: 90)
                TableColumn("Attribute") { Text($0.name).font(.body.monospaced()).textSelection(.enabled) }
                    .width(min: 140, ideal: 190)
                TableColumn("Type", value: \.syntax).width(min: 60, ideal: 90, max: 140)
                TableColumn("Value") { Text($0.value).textSelection(.enabled).help($0.value) }
            }
            .searchable(text: $filter, placement: .toolbar, prompt: "Filter attributes")
            Divider()
            HStack {
                Text("\(job.rawAttributes.count) attributes · \(job.userAgent)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy as Text") {
                    let text = job.rawAttributes.map { "[\($0.group)] \($0.name) (\($0.syntax)) = \($0.value)" }.joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .controlSize(.small)
            }
            .padding(8)
        }
    }
}

private struct DocumentPreview: View {
    let job: PrintJob
    let url: URL?

    var body: some View {
        if let url, FileManager.default.fileExists(atPath: url.path) {
            switch job.documentFormat {
            case "application/pdf":
                PDFKitView(url: url)
            case "image/jpeg", "image/png":
                if let image = NSImage(contentsOf: url) {
                    ScrollView([.horizontal, .vertical]) {
                        Image(nsImage: image).resizable().scaledToFit().padding()
                    }
                } else {
                    unavailable
                }
            default:
                unavailable
            }
        } else {
            ContentUnavailableView("No Document", systemImage: "doc.questionmark",
                                   description: Text("This job did not contain any document data."))
        }
    }

    private var unavailable: some View {
        ContentUnavailableView("No Preview", systemImage: "eye.slash",
                               description: Text("There is no preview for \(job.documentFormat). Use “Show in Finder” to open the raw data."))
    }
}

struct PDFKitView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.backgroundColor = .windowBackgroundColor
        view.document = PDFDocument(url: url)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
        }
    }
}
